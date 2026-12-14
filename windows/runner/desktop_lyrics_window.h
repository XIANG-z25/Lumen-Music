#ifndef RUNNER_DESKTOP_LYRICS_WINDOW_H_
#define RUNNER_DESKTOP_LYRICS_WINDOW_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>
#include <vector>

// Native always-on-top, per-pixel alpha Win32 layered window rendering
// customizable floating desktop lyrics with karaoke highlight & click-through lock.
class DesktopLyricsWindow {
 public:
  DesktopLyricsWindow() = default;
  ~DesktopLyricsWindow();

  DesktopLyricsWindow(const DesktopLyricsWindow&) = delete;
  DesktopLyricsWindow& operator=(const DesktopLyricsWindow&) = delete;

  void Initialize(HWND owner_hwnd, flutter::BinaryMessenger* messenger);
  void Dispose();

  void SetVisible(bool visible);
  void UpdateConfig(const flutter::EncodableMap* args);
  void UpdateLyricState(const flutter::EncodableMap* args);

 private:
  struct Config {
    bool enabled = false;
    bool locked = false;
    bool two_line_mode = true;
    bool karaoke_highlight = true;
    double font_size = 26.0;
    int font_weight = 700;
    std::wstring font_family;
    uint32_t active_color = 0xFFFA243C;
    uint32_t inactive_color = 0xFFF2F2F7;
    uint32_t stroke_color = 0xE6000000;
    double stroke_width = 1.6;
    uint32_t background_color = 0xFF141418;
    double background_opacity = 0.42;
    double corner_radius = 14.0;
    int align = 1;  // 0:left, 1:center, 2:right
    int width = 760;
    int height = 114;
    bool has_x = false;
    bool has_y = false;
    int x = 0;
    int y = 0;
  };

  struct ActionButton {
    RECT rect = {};
    const char* action = "";
    const wchar_t* glyph = L"";
  };

  static LRESULT CALLBACK WndProc(HWND hwnd,
                                  UINT message,
                                  WPARAM wparam,
                                  LPARAM lparam);
  LRESULT HandleMessage(HWND hwnd,
                        UINT message,
                        WPARAM wparam,
                        LPARAM lparam);

  bool EnsureWindowCreated();
  void DestroyWindowHandle();
  void ApplyWindowStylesAndBounds();
  void PaintLayered();
  void NotifyAction(const std::string& action);
  void NotifyPosition();
  int HitTestButton(int x, int y) const;

  HWND owner_hwnd_ = nullptr;
  HWND hwnd_ = nullptr;
  ULONG_PTR gdiplus_token_ = 0;
  bool gdiplus_started_ = false;
  bool class_registered_ = false;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  Config config_;
  std::wstring main_line_ = L"Lumen Music";
  std::wstring sub_line_;
  bool is_playing_ = false;
  double line_progress_ = 1.0;

  bool hovered_ = false;
  bool tracking_leave_ = false;
  int hover_button_index_ = -1;
  int pressed_button_index_ = -1;
  std::vector<ActionButton> buttons_;
};

#endif  // RUNNER_DESKTOP_LYRICS_WINDOW_H_
