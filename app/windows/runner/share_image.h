#ifndef RUNNER_SHARE_IMAGE_H_
#define RUNNER_SHARE_IMAGE_H_

#include <windows.h>
#include <cstdint>
#include <vector>

// Called only for an explicit paste command on the search screen.
std::vector<uint8_t> ReadShareImage(HWND owner);

#endif  // RUNNER_SHARE_IMAGE_H_
