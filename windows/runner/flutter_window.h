#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>
#include <vector>

#include "title_bar.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Title bar colours sent from Dart (conventions/title-bar.md).
  std::unique_ptr<TitleBar> title_bar_;

  // Paths a later launch asked to open (single instance). Held until Dart
  // calls "ready", then sent with "open" as they arrive.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      instance_channel_;
  std::vector<std::string> pending_paths_;
  bool dart_ready_ = false;

  void OpenPaths(std::vector<std::string> paths);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
