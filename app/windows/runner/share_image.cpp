#include "share_image.h"

#include <cstring>

namespace {
constexpr size_t kMaxBytes = 40 * 1024 * 1024;

struct ClipboardScope {
  ~ClipboardScope() { CloseClipboard(); }
};

// Windows can synthesize CF_BITMAP for DIB and DIBV5 clipboard formats.
// Let GDI normalize the pixel layout, stride, and palette, then return a BMP.
std::vector<uint8_t> EncodeBitmap(HBITMAP bitmap) {
  BITMAP source{};
  if (!bitmap || !GetObjectW(bitmap, sizeof(source), &source) ||
      source.bmWidth <= 0 || source.bmHeight <= 0) {
    return {};
  }
  constexpr DWORD offset = sizeof(BITMAPFILEHEADER) + sizeof(BITMAPINFOHEADER);
  const uint64_t pixels =
      static_cast<uint64_t>(source.bmWidth) * source.bmHeight;
  if (pixels > (kMaxBytes - offset) / 4) return {};

  BITMAPFILEHEADER file{};
  file.bfType = 0x4D42;
  file.bfOffBits = offset;
  file.bfSize = offset + static_cast<DWORD>(pixels * 4);
  BITMAPINFO info{};
  auto& header = info.bmiHeader;
  header.biSize = sizeof(header);
  header.biWidth = source.bmWidth;
  header.biHeight = source.bmHeight;
  header.biPlanes = 1;
  header.biBitCount = 32;
  header.biCompression = BI_RGB;

  std::vector<uint8_t> bytes(file.bfSize);
  HDC dc = GetDC(nullptr);
  if (!dc) return {};
  const int lines = GetDIBits(dc, bitmap, 0, source.bmHeight,
                              bytes.data() + offset, &info, DIB_RGB_COLORS);
  ReleaseDC(nullptr, dc);
  if (lines != source.bmHeight) return {};
  std::memcpy(bytes.data(), &file, sizeof(file));
  std::memcpy(bytes.data() + sizeof(file), &header, sizeof(header));
  return bytes;
}
}  // namespace

std::vector<uint8_t> ReadShareImage(HWND owner) {
  // Native text editing keeps priority for copied web content.
  if (IsClipboardFormatAvailable(CF_UNICODETEXT) || !OpenClipboard(owner)) {
    return {};
  }
  const ClipboardScope close;
  const UINT png = RegisterClipboardFormatW(L"PNG");
  if (png && IsClipboardFormatAvailable(png)) {
    const HANDLE data = GetClipboardData(png);
    const auto size = data ? GlobalSize(data) : 0;
    if (size && size <= kMaxBytes) {
      const auto* start = static_cast<const uint8_t*>(GlobalLock(data));
      if (start) {
        std::vector<uint8_t> bytes(start, start + size);
        GlobalUnlock(data);
        return bytes;
      }
    }
  }
  return EncodeBitmap(static_cast<HBITMAP>(GetClipboardData(CF_BITMAP)));
}
