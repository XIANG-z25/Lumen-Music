#include "desktop_lyrics_window.h"

#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <cstdint>

using std::max;
using std::min;
#include <gdiplus.h>
#include <flutter/standard_method_codec.h>

namespace {

constexpr wchar_t kDesktopLyricsWindowClass[] = L"LumenMusicDesktopLyricsWnd";

std::wstring Utf16FromUtf8Lyrics(const std::string& utf8) {
  if (utf8.empty()) {
    return std::wstring();
  }
  const int required = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (required <= 0) {
    return std::wstring();
  }
  std::wstring wide(static_cast<size_t>(required), L'\0');
  const int converted = ::MultiByteToWideChar(
      CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), wide.data(),
      required);
  if (converted <= 0) {
    return std::wstring();
  }
  return wide;
}

std::string GetStr(const flutter::EncodableMap* m, const char* key) {
  if (!m) return std::string();
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return std::string();
  if (const auto* val = std::get_if<std::string>(&it->second)) {
    return *val;
  }
  return std::string();
}

bool GetBoolVal(const flutter::EncodableMap* m, const char* key, bool def) {
  if (!m) return def;
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return def;
  if (const auto* val = std::get_if<bool>(&it->second)) {
    return *val;
  }
  return def;
}

double GetDoubleVal(const flutter::EncodableMap* m,
                    const char* key,
                    double def,
                    bool* found = nullptr) {
  if (found) *found = false;
  if (!m) return def;
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return def;
  if (const auto* val = std::get_if<double>(&it->second)) {
    if (found) *found = true;
    return *val;
  }
  if (const auto* val_i = std::get_if<int32_t>(&it->second)) {
    if (found) *found = true;
    return static_cast<double>(*val_i);
  }
  if (const auto* val_l = std::get_if<int64_t>(&it->second)) {
    if (found) *found = true;
    return static_cast<double>(*val_l);
  }
  return def;
}

int64_t GetIntVal(const flutter::EncodableMap* m,
                  const char* key,
                  int64_t def) {
  if (!m) return def;
  const auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return def;
  if (const auto* val_i = std::get_if<int32_t>(&it->second)) {
    return static_cast<int64_t>(*val_i);
  }
  if (const auto* val_l = std::get_if<int64_t>(&it->second)) {
    return *val_l;
  }
  if (const auto* val_d = std::get_if<double>(&it->second)) {
    return static_cast<int64_t>(*val_d);
  }
  return def;
}

Gdiplus::Color ArgbToGdiColor(uint32_t argb, double alpha_override = -1.0) {
  BYTE a = static_cast<BYTE>((argb >> 24) & 0xFF);
  if (alpha_override >= 0.0) {
    const double clamped = std::clamp(alpha_override, 0.0, 1.0);
    a = static_cast<BYTE>(std::lround(clamped * 255.0));
  }
  const BYTE r = static_cast<BYTE>((argb >> 16) & 0xFF);
  const BYTE g = static_cast<BYTE>((argb >> 8) & 0xFF);
  const BYTE b = static_cast<BYTE>(argb & 0xFF);
  return Gdiplus::Color(a, r, g, b);
}

void AddRoundedRectPath(Gdiplus::GraphicsPath* path,
                        const Gdiplus::RectF& rect,
                        Gdiplus::REAL radius) {
  const Gdiplus::REAL max_r = min(rect.Width, rect.Height) * 0.5f;
  const Gdiplus::REAL r = std::clamp(radius, 0.0f, max_r);
  if (r <= 0.5f) {
    path->AddRectangle(rect);
    return;
  }
  const Gdiplus::REAL d = r * 2.0f;
  path->AddArc(rect.X, rect.Y, d, d, 180.0f, 90.0f);
  path->AddArc(rect.GetRight() - d, rect.Y, d, d, 270.0f, 90.0f);
  path->AddArc(rect.GetRight() - d, rect.GetBottom() - d, d, d, 0.0f, 90.0f);
  path->AddArc(rect.X, rect.GetBottom() - d, d, d, 90.0f, 90.0f);
  path->CloseFigure();
}

}  // namespace

DesktopLyricsWindow::~DesktopLyricsWindow() {
  Dispose();
}

void DesktopLyricsWindow::Initialize(HWND owner_hwnd,
                                      flutter::BinaryMessenger* messenger) {
  owner_hwnd_ = owner_hwnd;

  Gdiplus::GdiplusStartupInput input;
  if (!gdiplus_started_ &&
      Gdiplus::GdiplusStartup(&gdiplus_token_, &input, nullptr) == Gdiplus::Ok) {
    gdiplus_started_ = true;
  }

  if (messenger) {
    channel_ =
        std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
            messenger, "com.lumenmusic/desktop_lyrics",
            &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const flutter::MethodCall<flutter::EncodableValue>& call,
               std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                   result) {
          const auto* args =
              std::get_if<flutter::EncodableMap>(call.arguments());
          const std::string& method = call.method_name();

          if (method == "hasOverlayPermission" ||
              method == "requestOverlayPermission") {
            result->Success(flutter::EncodableValue(true));
            return;
          }
          if (method == "setVisible") {
            const bool visible = GetBoolVal(args, "visible", false);
            SetVisible(visible);
            result->Success(flutter::EncodableValue(true));
            return;
          }
          if (method == "updateConfig") {
            UpdateConfig(args);
            result->Success(flutter::EncodableValue(true));
            return;
          }
          if (method == "updateLyricState") {
            UpdateLyricState(args);
            result->Success(flutter::EncodableValue(true));
            return;
          }
          if (method == "destroy") {
            SetVisible(false);
            DestroyWindowHandle();
            result->Success(flutter::EncodableValue(true));
            return;
          }
          result->NotImplemented();
        });
  }
}

void DesktopLyricsWindow::Dispose() {
  if (channel_) {
    channel_->SetMethodCallHandler(nullptr);
    channel_.reset();
  }
  DestroyWindowHandle();
  if (class_registered_) {
    ::UnregisterClassW(kDesktopLyricsWindowClass, ::GetModuleHandleW(nullptr));
    class_registered_ = false;
  }
  if (gdiplus_started_) {
    Gdiplus::GdiplusShutdown(gdiplus_token_);
    gdiplus_started_ = false;
    gdiplus_token_ = 0;
  }
  owner_hwnd_ = nullptr;
}

bool DesktopLyricsWindow::EnsureWindowCreated() {
  if (hwnd_ && ::IsWindow(hwnd_)) {
    return true;
  }

  HINSTANCE hinst = ::GetModuleHandleW(nullptr);
  if (!class_registered_) {
    WNDCLASSEXW wc = {};
    wc.cbSize = sizeof(WNDCLASSEXW);
    wc.style = CS_HREDRAW | CS_VREDRAW;
    wc.lpfnWndProc = DesktopLyricsWindow::WndProc;
    wc.hInstance = hinst;
    wc.hCursor = ::LoadCursorW(nullptr, IDC_SIZEALL);
    wc.lpszClassName = kDesktopLyricsWindowClass;
    if (::RegisterClassExW(&wc) == 0 &&
        ::GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
      return false;
    }
    class_registered_ = true;
  }

  RECT work = {};
  ::SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  const int screen_w = max(800, static_cast<int>(work.right - work.left));

  const int init_w = std::clamp(config_.width, 420, screen_w - 40);
  const int init_h = std::clamp(config_.height, 72, 260);
  const int init_x = config_.has_x
                         ? config_.x
                         : static_cast<int>(work.left) + (screen_w - init_w) / 2;
  const int init_y = config_.has_y
                         ? config_.y
                         : static_cast<int>(work.bottom) - init_h - 46;
  config_.x = std::clamp(init_x, static_cast<int>(work.left) - init_w + 80,
                         static_cast<int>(work.right) - 80);
  config_.y = std::clamp(init_y, static_cast<int>(work.top),
                         static_cast<int>(work.bottom) - 40);

  DWORD ex_style =
      WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
  if (config_.locked) {
    ex_style |= WS_EX_TRANSPARENT;
  }

  hwnd_ = ::CreateWindowExW(
      ex_style, kDesktopLyricsWindowClass, L"Lumen Music Desktop Lyrics",
      WS_POPUP, config_.x, config_.y, init_w, init_h, nullptr, nullptr, hinst,
      this);
  return hwnd_ != nullptr;
}

void DesktopLyricsWindow::DestroyWindowHandle() {
  if (hwnd_ && ::IsWindow(hwnd_)) {
    ::DestroyWindow(hwnd_);
  }
  hwnd_ = nullptr;
  hovered_ = false;
  tracking_leave_ = false;
  hover_button_index_ = -1;
  pressed_button_index_ = -1;
}

void DesktopLyricsWindow::SetVisible(bool visible) {
  config_.enabled = visible;
  if (!visible) {
    if (hwnd_ && ::IsWindow(hwnd_)) {
      ::ShowWindow(hwnd_, SW_HIDE);
    }
    hovered_ = false;
    hover_button_index_ = -1;
    pressed_button_index_ = -1;
    return;
  }
  if (!EnsureWindowCreated()) {
    return;
  }
  ApplyWindowStylesAndBounds();
  PaintLayered();
  ::ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
}

void DesktopLyricsWindow::UpdateConfig(const flutter::EncodableMap* args) {
  if (!args) return;
  config_.enabled = GetBoolVal(args, "enabled", config_.enabled);
  config_.locked = GetBoolVal(args, "locked", config_.locked);
  config_.two_line_mode =
      GetBoolVal(args, "twoLineMode", config_.two_line_mode);
  config_.karaoke_highlight =
      GetBoolVal(args, "karaokeHighlight", config_.karaoke_highlight);
  config_.font_size =
      std::clamp(GetDoubleVal(args, "fontSize", config_.font_size), 14.0, 52.0);
  config_.font_weight = static_cast<int>(
      std::clamp<int64_t>(GetIntVal(args, "fontWeight", config_.font_weight),
                          400, 800));
  config_.font_family = Utf16FromUtf8Lyrics(GetStr(args, "fontFamily"));
  config_.active_color = static_cast<uint32_t>(
      GetIntVal(args, "activeColorValue", config_.active_color));
  config_.inactive_color = static_cast<uint32_t>(
      GetIntVal(args, "inactiveColorValue", config_.inactive_color));
  config_.stroke_color = static_cast<uint32_t>(
      GetIntVal(args, "strokeColorValue", config_.stroke_color));
  config_.stroke_width =
      std::clamp(GetDoubleVal(args, "strokeWidth", config_.stroke_width), 0.0,
                 4.5);
  config_.background_color = static_cast<uint32_t>(
      GetIntVal(args, "backgroundColorValue", config_.background_color));
  config_.background_opacity = std::clamp(
      GetDoubleVal(args, "backgroundOpacity", config_.background_opacity), 0.0,
      0.92);
  config_.corner_radius =
      std::clamp(GetDoubleVal(args, "cornerRadius", config_.corner_radius), 0.0,
                 28.0);
  const std::string align_str = GetStr(args, "textAlign");
  if (align_str == "left") {
    config_.align = 0;
  } else if (align_str == "right") {
    config_.align = 2;
  } else {
    config_.align = 1;
  }
  config_.width = static_cast<int>(std::lround(
      std::clamp(GetDoubleVal(args, "windowWidth", config_.width), 420.0, 1280.0)));
  config_.height = static_cast<int>(std::lround(
      std::clamp(GetDoubleVal(args, "windowHeight", config_.height), 72.0, 260.0)));

  bool found_x = false;
  bool found_y = false;
  const double wx = GetDoubleVal(args, "windowX", 0.0, &found_x);
  const double wy = GetDoubleVal(args, "windowY", 0.0, &found_y);
  if (found_x && found_y) {
    config_.has_x = true;
    config_.has_y = true;
    config_.x = static_cast<int>(std::lround(wx));
    config_.y = static_cast<int>(std::lround(wy));
  } else {
    config_.has_x = false;
    config_.has_y = false;
  }

  if (config_.locked) {
    hovered_ = false;
    hover_button_index_ = -1;
    pressed_button_index_ = -1;
  }

  if (config_.enabled) {
    if (EnsureWindowCreated()) {
      ApplyWindowStylesAndBounds();
      PaintLayered();
      if (!::IsWindowVisible(hwnd_)) {
        ::ShowWindow(hwnd_, SW_SHOWNOACTIVATE);
      }
    }
  } else if (hwnd_ && ::IsWindow(hwnd_)) {
    ::ShowWindow(hwnd_, SW_HIDE);
  }
}

void DesktopLyricsWindow::UpdateLyricState(const flutter::EncodableMap* args) {
  if (!args) return;
  const std::string main_utf8 = GetStr(args, "mainLine");
  const std::string sub_utf8 = GetStr(args, "subLine");
  std::wstring next_main = Utf16FromUtf8Lyrics(main_utf8);
  if (next_main.empty()) {
    next_main = L"Lumen Music";
  }
  const std::wstring next_sub = Utf16FromUtf8Lyrics(sub_utf8);
  const bool next_playing = GetBoolVal(args, "isPlaying", is_playing_);
  const double next_progress =
      std::clamp(GetDoubleVal(args, "lineProgress", 1.0), 0.0, 1.0);

  if (next_main == main_line_ &&
      next_sub == sub_line_ &&
      next_playing == is_playing_ &&
      std::abs(next_progress - line_progress_) < 0.002) {
    return;
  }

  main_line_ = std::move(next_main);
  sub_line_ = next_sub;
  is_playing_ = next_playing;
  line_progress_ = next_progress;

  if (config_.enabled && hwnd_ && ::IsWindow(hwnd_)) {
    PaintLayered();
  }
}

void DesktopLyricsWindow::ApplyWindowStylesAndBounds() {
  if (!hwnd_ || !::IsWindow(hwnd_)) return;

  LONG_PTR ex_style = ::GetWindowLongPtrW(hwnd_, GWL_EXSTYLE);
  ex_style |= WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
  if (config_.locked) {
    ex_style |= WS_EX_TRANSPARENT;
  } else {
    ex_style &= ~WS_EX_TRANSPARENT;
  }
  ::SetWindowLongPtrW(hwnd_, GWL_EXSTYLE, ex_style);

  RECT work = {};
  ::SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
  const int screen_w = max(800, static_cast<int>(work.right - work.left));
  const int w = std::clamp(config_.width, 420, screen_w - 40);
  const int h = std::clamp(config_.height, 72, 260);
  int x = config_.x;
  int y = config_.y;
  if (!config_.has_x || !config_.has_y) {
    x = static_cast<int>(work.left) + (screen_w - w) / 2;
    y = static_cast<int>(work.bottom) - h - 46;
    config_.x = x;
    config_.y = y;
  }

  ::SetWindowPos(hwnd_, HWND_TOPMOST, x, y, w, h,
                 SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

void DesktopLyricsWindow::PaintLayered() {
  if (!hwnd_ || !::IsWindow(hwnd_) || !gdiplus_started_) {
    return;
  }

  RECT rc = {};
  ::GetWindowRect(hwnd_, &rc);
  const int width = max(1, static_cast<int>(rc.right - rc.left));
  const int height = max(1, static_cast<int>(rc.bottom - rc.top));

  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = width;
  bmi.bmiHeader.biHeight = -height;
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  void* bits = nullptr;
  HDC screen_dc = ::GetDC(nullptr);
  HDC mem_dc = ::CreateCompatibleDC(screen_dc);
  HBITMAP dib =
      ::CreateDIBSection(screen_dc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (!dib || !bits) {
    if (dib) ::DeleteObject(dib);
    ::DeleteDC(mem_dc);
    ::ReleaseDC(nullptr, screen_dc);
    return;
  }

  HGDIOBJ old_bmp = ::SelectObject(mem_dc, dib);

  {
    Gdiplus::Graphics graphics(mem_dc);
    graphics.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    graphics.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHighQuality);
    graphics.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
    graphics.Clear(Gdiplus::Color(0, 0, 0, 0));

    const bool show_toolbar = hovered_ && !config_.locked;
    const double bg_alpha =
        show_toolbar ? max(config_.background_opacity, 0.56)
                     : config_.background_opacity;

    if (bg_alpha > 0.01) {
      Gdiplus::RectF bg_rect(1.0f, 1.0f, static_cast<Gdiplus::REAL>(width - 2),
                           static_cast<Gdiplus::REAL>(height - 2));
      Gdiplus::GraphicsPath bg_path;
      AddRoundedRectPath(&bg_path, bg_rect,
                         static_cast<Gdiplus::REAL>(config_.corner_radius));
      Gdiplus::SolidBrush bg_brush(
          ArgbToGdiColor(config_.background_color, bg_alpha));
      graphics.FillPath(&bg_brush, &bg_path);

      if (show_toolbar) {
        Gdiplus::Pen border_pen(Gdiplus::Color(64, 255, 255, 255), 1.0f);
        graphics.DrawPath(&border_pen, &bg_path);
      }
    }

    buttons_.clear();
    const float toolbar_h = show_toolbar ? 26.0f : 0.0f;
    if (show_toolbar) {
      struct BtnDef {
        const char* action;
        const wchar_t* glyph;
      };
      const BtnDef defs[] = {
          {"prev", L"\u23EE"},
          {"playPause", is_playing_ ? L"\u23F8" : L"\u25B6"},
          {"next", L"\u23ED"},
          {"toggleLock", L"\U0001F512"},
          {"openSettings", L"\u2699"},
          {"close", L"\u2715"},
      };
      constexpr int kCount = 6;
      const int btn_w = 28;
      const int btn_h = 20;
      const int gap = 4;
      const int total_w = kCount * btn_w + (kCount - 1) * gap;
      const int start_x = max(8, (width - total_w) / 2);
      const int start_y = 5;

      Gdiplus::FontFamily btn_ff(L"Segoe UI Symbol");
      Gdiplus::Font btn_font(&btn_ff, 11.5f, Gdiplus::FontStyleRegular,
                             Gdiplus::UnitPixel);
      Gdiplus::StringFormat btn_fmt;
      btn_fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
      btn_fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);

      for (int i = 0; i < kCount; ++i) {
        RECT r = {start_x + i * (btn_w + gap), start_y,
                  start_x + i * (btn_w + gap) + btn_w, start_y + btn_h};
        buttons_.push_back(ActionButton{r, defs[i].action, defs[i].glyph});

        Gdiplus::RectF rf(static_cast<Gdiplus::REAL>(r.left),
                          static_cast<Gdiplus::REAL>(r.top),
                          static_cast<Gdiplus::REAL>(btn_w),
                          static_cast<Gdiplus::REAL>(btn_h));
        Gdiplus::GraphicsPath bp;
        AddRoundedRectPath(&bp, rf, 6.0f);
        const bool is_hov = (i == hover_button_index_);
        Gdiplus::SolidBrush b_fill(
            is_hov ? Gdiplus::Color(90, 255, 255, 255)
                   : Gdiplus::Color(34, 255, 255, 255));
        graphics.FillPath(&b_fill, &bp);
        Gdiplus::SolidBrush txt_b(Gdiplus::Color(240, 255, 255, 255));
        graphics.DrawString(defs[i].glyph, -1, &btn_font, rf, &btn_fmt,
                            &txt_b);
      }
    }

    const wchar_t* chosen_font = config_.font_family.empty()
                                     ? L"Microsoft YaHei UI"
                                     : config_.font_family.c_str();
    Gdiplus::FontFamily ff(chosen_font);
    const bool bold = config_.font_weight >= 600;
    const int font_style =
        bold ? Gdiplus::FontStyleBold : Gdiplus::FontStyleRegular;

    const Gdiplus::REAL main_em = static_cast<Gdiplus::REAL>(config_.font_size);
    const Gdiplus::REAL sub_em =
        max(12.0f, static_cast<Gdiplus::REAL>(config_.font_size * 0.62));
    const Gdiplus::REAL pad_x = 18.0f;
    const Gdiplus::REAL content_w = max(80.0f, static_cast<Gdiplus::REAL>(width) - pad_x * 2.0f);
    const bool show_sub = config_.two_line_mode && !sub_line_.empty();

    const Gdiplus::REAL top_offset = show_toolbar ? (toolbar_h + 2.0f) : 6.0f;
    const Gdiplus::REAL avail_h =
        max(30.0f, static_cast<Gdiplus::REAL>(height) - top_offset - 6.0f);
    const Gdiplus::REAL line_gap = show_sub ? 4.0f : 0.0f;
    const Gdiplus::REAL main_box_h =
        show_sub ? (avail_h - line_gap) * 0.58f : avail_h;
    const Gdiplus::REAL sub_box_h = show_sub ? (avail_h - line_gap) * 0.42f : 0.0f;

    Gdiplus::RectF main_rect(pad_x, top_offset, content_w, main_box_h);
    Gdiplus::RectF sub_rect(pad_x, top_offset + main_box_h + line_gap,
                            content_w, sub_box_h);

    Gdiplus::StringFormat fmt;
    if (config_.align == 0) {
      fmt.SetAlignment(Gdiplus::StringAlignmentNear);
    } else if (config_.align == 2) {
      fmt.SetAlignment(Gdiplus::StringAlignmentFar);
    } else {
      fmt.SetAlignment(Gdiplus::StringAlignmentCenter);
    }
    fmt.SetLineAlignment(Gdiplus::StringAlignmentCenter);
    fmt.SetFormatFlags(Gdiplus::StringFormatFlagsNoWrap);
    fmt.SetTrimming(Gdiplus::StringTrimmingEllipsisCharacter);

    Gdiplus::GraphicsPath main_path;
    main_path.AddString(main_line_.c_str(), -1, &ff, font_style, main_em,
                        main_rect, &fmt);

    if (config_.stroke_width > 0.05) {
      Gdiplus::Pen stroke_pen(
          ArgbToGdiColor(config_.stroke_color),
          static_cast<Gdiplus::REAL>(config_.stroke_width * 2.0));
      stroke_pen.SetLineJoin(Gdiplus::LineJoinRound);
      graphics.DrawPath(&stroke_pen, &main_path);
    }

    Gdiplus::SolidBrush inactive_brush(ArgbToGdiColor(config_.inactive_color));
    graphics.FillPath(&inactive_brush, &main_path);

    const double prog = config_.karaoke_highlight ? line_progress_ : 1.0;
    if (prog > 0.005) {
      Gdiplus::RectF bounds;
      main_path.GetBounds(&bounds);
      if (bounds.Width > 0.5f) {
        Gdiplus::Region prev_clip;
        graphics.GetClip(&prev_clip);
        const Gdiplus::REAL clip_w =
            bounds.Width * static_cast<Gdiplus::REAL>(prog);
        Gdiplus::RectF clip_rect(bounds.X - 4.0f, bounds.Y - 6.0f,
                                 clip_w + 4.0f, bounds.Height + 12.0f);
        graphics.SetClip(clip_rect, Gdiplus::CombineModeIntersect);
        Gdiplus::SolidBrush active_brush(ArgbToGdiColor(config_.active_color));
        graphics.FillPath(&active_brush, &main_path);
        graphics.SetClip(&prev_clip);
      }
    }

    if (show_sub) {
      Gdiplus::GraphicsPath sub_path;
      sub_path.AddString(sub_line_.c_str(), -1, &ff, Gdiplus::FontStyleRegular,
                         sub_em, sub_rect, &fmt);
      if (config_.stroke_width > 0.05) {
        Gdiplus::Pen sub_stroke_pen(
            ArgbToGdiColor(config_.stroke_color),
            static_cast<Gdiplus::REAL>(config_.stroke_width * 1.5));
        sub_stroke_pen.SetLineJoin(Gdiplus::LineJoinRound);
        graphics.DrawPath(&sub_stroke_pen, &sub_path);
      }
      Gdiplus::SolidBrush sub_brush(
          ArgbToGdiColor(config_.inactive_color, 0.88));
      graphics.FillPath(&sub_brush, &sub_path);
    }
  }

  POINT dst_pt = {rc.left, rc.top};
  SIZE wnd_size = {width, height};
  POINT src_pt = {0, 0};
  BLENDFUNCTION blend = {};
  blend.BlendOp = AC_SRC_OVER;
  blend.SourceConstantAlpha = 255;
  blend.AlphaFormat = AC_SRC_ALPHA;

  ::UpdateLayeredWindow(hwnd_, screen_dc, &dst_pt, &wnd_size, mem_dc, &src_pt,
                        0, &blend, ULW_ALPHA);

  ::SelectObject(mem_dc, old_bmp);
  ::DeleteObject(dib);
  ::DeleteDC(mem_dc);
  ::ReleaseDC(nullptr, screen_dc);
}

int DesktopLyricsWindow::HitTestButton(int x, int y) const {
  POINT pt = {x, y};
  for (size_t i = 0; i < buttons_.size(); ++i) {
    if (::PtInRect(&buttons_[i].rect, pt)) {
      return static_cast<int>(i);
    }
  }
  return -1;
}

void DesktopLyricsWindow::NotifyAction(const std::string& action) {
  if (!channel_) return;
  flutter::EncodableMap map;
  map[flutter::EncodableValue("action")] = flutter::EncodableValue(action);
  channel_->InvokeMethod("onDesktopLyricsAction",
                         std::make_unique<flutter::EncodableValue>(map));
}

void DesktopLyricsWindow::NotifyPosition() {
  if (!channel_ || !hwnd_ || !::IsWindow(hwnd_)) return;
  RECT rc = {};
  ::GetWindowRect(hwnd_, &rc);
  config_.has_x = true;
  config_.has_y = true;
  config_.x = rc.left;
  config_.y = rc.top;

  flutter::EncodableMap map;
  map[flutter::EncodableValue("action")] =
      flutter::EncodableValue("positionChanged");
  map[flutter::EncodableValue("x")] =
      flutter::EncodableValue(static_cast<double>(rc.left));
  map[flutter::EncodableValue("y")] =
      flutter::EncodableValue(static_cast<double>(rc.top));
  map[flutter::EncodableValue("width")] =
      flutter::EncodableValue(static_cast<double>(rc.right - rc.left));
  map[flutter::EncodableValue("height")] =
      flutter::EncodableValue(static_cast<double>(rc.bottom - rc.top));
  channel_->InvokeMethod("onDesktopLyricsAction",
                         std::make_unique<flutter::EncodableValue>(map));
}

LRESULT CALLBACK DesktopLyricsWindow::WndProc(HWND hwnd,
                                              UINT message,
                                              WPARAM wparam,
                                              LPARAM lparam) {
  if (message == WM_NCCREATE) {
    auto* cs = reinterpret_cast<CREATESTRUCTW*>(lparam);
    auto* self = static_cast<DesktopLyricsWindow*>(cs->lpCreateParams);
    ::SetWindowLongPtrW(hwnd, GWLP_USERDATA,
                        reinterpret_cast<LONG_PTR>(self));
  }
  auto* self = reinterpret_cast<DesktopLyricsWindow*>(
      ::GetWindowLongPtrW(hwnd, GWLP_USERDATA));
  if (self) {
    return self->HandleMessage(hwnd, message, wparam, lparam);
  }
  return ::DefWindowProcW(hwnd, message, wparam, lparam);
}

LRESULT DesktopLyricsWindow::HandleMessage(HWND hwnd,
                                           UINT message,
                                           WPARAM wparam,
                                           LPARAM lparam) {
  switch (message) {
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;

    case WM_MOUSEMOVE: {
      if (config_.locked) break;
      if (!tracking_leave_) {
        TRACKMOUSEEVENT tme = {};
        tme.cbSize = sizeof(tme);
        tme.dwFlags = TME_LEAVE;
        tme.hwndTrack = hwnd;
        ::TrackMouseEvent(&tme);
        tracking_leave_ = true;
      }
      const int x = GET_X_LPARAM(lparam);
      const int y = GET_Y_LPARAM(lparam);
      const int next_btn = HitTestButton(x, y);
      if (!hovered_ || next_btn != hover_button_index_) {
        hovered_ = true;
        hover_button_index_ = next_btn;
        ::SetCursor(::LoadCursorW(nullptr,
                                  next_btn >= 0 ? IDC_HAND : IDC_SIZEALL));
        PaintLayered();
      }
      return 0;
    }

    case WM_MOUSELEAVE:
      tracking_leave_ = false;
      if (hovered_) {
        hovered_ = false;
        hover_button_index_ = -1;
        pressed_button_index_ = -1;
        PaintLayered();
      }
      return 0;

    case WM_SETCURSOR:
      if (!config_.locked && LOWORD(lparam) == HTCLIENT) {
        ::SetCursor(::LoadCursorW(
            nullptr, hover_button_index_ >= 0 ? IDC_HAND : IDC_SIZEALL));
        return TRUE;
      }
      break;

    case WM_LBUTTONDOWN: {
      if (config_.locked) break;
      const int x = GET_X_LPARAM(lparam);
      const int y = GET_Y_LPARAM(lparam);
      const int btn = HitTestButton(x, y);
      if (btn >= 0) {
        pressed_button_index_ = btn;
        return 0;
      }
      pressed_button_index_ = -1;
      ::ReleaseCapture();
      ::SendMessageW(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
      return 0;
    }

    case WM_LBUTTONUP: {
      if (config_.locked) break;
      const int x = GET_X_LPARAM(lparam);
      const int y = GET_Y_LPARAM(lparam);
      const int btn = HitTestButton(x, y);
      if (btn >= 0 && btn == pressed_button_index_) {
        const std::string action = buttons_[static_cast<size_t>(btn)].action;
        pressed_button_index_ = -1;
        NotifyAction(action);
        return 0;
      }
      pressed_button_index_ = -1;
      return 0;
    }

    case WM_EXITSIZEMOVE:
      NotifyPosition();
      return 0;

    default:
      break;
  }
  return ::DefWindowProcW(hwnd, message, wparam, lparam);
}
