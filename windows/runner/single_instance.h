#ifndef RUNNER_SINGLE_INSTANCE_H_
#define RUNNER_SINGLE_INSTANCE_H_

#include <windows.h>

#include <string>
#include <vector>

// The app runs as a single instance. The first process owns a named mutex;
// a later launch finds the first window (marked with kSingleInstanceProp),
// sends it the paths from its command line (WM_COPYDATA) and brings it to
// the front, then exits. Debug builds use their own name (".dev", like the
// macOS Debug bundle id) so a dev build does not hand over to an installed
// release.
#ifdef _DEBUG
#define SINGLE_INSTANCE_NAME L"art.zoomon.daylightsoundlab.dev"
#else
#define SINGLE_INSTANCE_NAME L"art.zoomon.daylightsoundlab"
#endif

// Window property that marks the primary window.
constexpr const wchar_t* kSingleInstanceProp = SINGLE_INSTANCE_NAME;

// WM_COPYDATA tag for "open these paths" (UTF-8, separated by '\n').
constexpr ULONG_PTR kOpenPathsTag = 0x44534C31;  // 'DSL1'

class SingleInstance {
 public:
  SingleInstance();
  ~SingleInstance();

  // True if this process is the first one (it keeps the mutex).
  bool IsPrimary() const { return primary_; }

  // Sends this process's command-line paths (made absolute) to the primary
  // window and brings it to the front. Returns false if the window could not
  // be found in time.
  bool ForwardToPrimary() const;

 private:
  HANDLE mutex_ = nullptr;
  bool primary_ = true;
};

// Splits a WM_COPYDATA payload sent by ForwardToPrimary into paths.
std::vector<std::string> ParseOpenPaths(const COPYDATASTRUCT* data);

#endif  // RUNNER_SINGLE_INSTANCE_H_
