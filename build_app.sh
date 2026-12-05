#!/bin/zsh
set -euo pipefail

APP_NAME="OptimizeGallery"
APP_DISPLAY_NAME="Optimize Gallery"
APP_VERSION="${APP_VERSION:-2.2}"
APP_BUILD="${APP_BUILD:-18}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
SCRATCH_DIR="${SCRIPT_DIR}/.build"
APP_BUNDLE="${SCRIPT_DIR}/${APP_NAME}.app"
MC_DIR="${TMPDIR:-/tmp}/clang-mc"

echo "Building ${APP_NAME} v${APP_VERSION} (${APP_BUILD})..."
CLANG_MODULE_CACHE_PATH="${MC_DIR}" swift build --disable-sandbox --scratch-path "${SCRATCH_DIR}" -c release

BIN_PATH="${SCRATCH_DIR}/release/${APP_NAME}"
if [[ ! -x "${BIN_PATH}" ]]; then
    BIN_PATH="$(CLANG_MODULE_CACHE_PATH="${MC_DIR}" swift build --disable-sandbox --scratch-path "${SCRATCH_DIR}" -c release --show-bin-path)/${APP_NAME}"
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# Bundle static ffmpeg / ffprobe if present in Vendor/bin/
for tool in ffmpeg ffprobe; do
    if [[ -f "${SCRIPT_DIR}/Vendor/bin/${tool}" ]]; then
        cp "${SCRIPT_DIR}/Vendor/bin/${tool}" "${APP_BUNDLE}/Contents/Resources/${tool}"
        chmod +x "${APP_BUNDLE}/Contents/Resources/${tool}"
        echo "Bundled ${tool} into Contents/Resources/"
    fi
done

# Generate AppIcon.icns
ICONSET_DIR="${TMPDIR:-/tmp}/${APP_NAME}.iconset"
rm -rf "${ICONSET_DIR}"
mkdir -p "${ICONSET_DIR}"

CLANG_MODULE_CACHE_PATH="${MC_DIR}" swift - "${ICONSET_DIR}" << 'SWIFT_ICON'
import AppKit
import Foundation

let iconsetPath = CommandLine.arguments[1]
let sizes = [16, 32, 64, 128, 256, 512, 1024]

func renderIcon(px: Int) -> Data? {
    let size = NSSize(width: px, height: px)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let rect = NSRect(origin: .zero, size: size)
    let inset = CGFloat(px) * 0.08
    let cardRect = rect.insetBy(dx: inset, dy: inset)
    let radius = CGFloat(px) * 0.20
    let path = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)

    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.14, green: 0.50, blue: 0.98, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.36, green: 0.24, blue: 0.88, alpha: 1.0)
    )!
    gradient.draw(in: path, angle: -45)

    let config = NSImage.SymbolConfiguration(pointSize: CGFloat(px) * 0.44, weight: .semibold)
        .applying(.init(paletteColors: [.white]))
    if let symbol = NSImage(systemSymbolName: "photo.stack.fill", accessibilityDescription: nil)?
        .withSymbolConfiguration(config) {
        let symSize = symbol.size
        let symRect = NSRect(
            x: (CGFloat(px) - symSize.width) / 2,
            y: (CGFloat(px) - symSize.height) / 2,
            width: symSize.width,
            height: symSize.height
        )
        symbol.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for px in sizes {
    if let data = renderIcon(px: px) {
        let outURL = URL(fileURLWithPath: iconsetPath).appendingPathComponent("icon_\(px).png")
        try? data.write(to: outURL)
    }
}
SWIFT_ICON

python3 - "${ICONSET_DIR}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns" << 'PY_ICNS'
import os
import struct
import sys

iconset_dir, out_path = sys.argv[1], sys.argv[2]
# Порядок чанков — как у Apple: чередование 16/32, 32/64, 256/512 ...
# Внутри пары сначала идёт @1x, затем @2x.
chunks_spec = [
    (b"icp4", "icon_16.png", 16),
    (b"ic11", "icon_32.png", 32),
    (b"icp5", "icon_32.png", 32),
    (b"ic12", "icon_64.png", 64),
    (b"icp6", "icon_64.png", 64),
    (b"ic07", "icon_128.png", 128),
    (b"ic13", "icon_256.png", 256),
    (b"ic08", "icon_256.png", 256),
    (b"ic14", "icon_512.png", 512),
    (b"ic09", "icon_512.png", 512),
    (b"ic10", "icon_1024.png", 1024),
]

chunks = []
for ostype, filename, expected_px in chunks_spec:
    with open(os.path.join(iconset_dir, filename), "rb") as f:
        payload = f.read()
    if len(payload) < 24 or not payload.startswith(b"\x89PNG\r\n\x1a\n"):
        sys.exit(f"Invalid PNG signature in {filename} for {ostype.decode()}")
    w, h = struct.unpack(">II", payload[16:24])
    if (w, h) != (expected_px, expected_px):
        sys.exit(f"PNG dimension mismatch for {ostype.decode()} ({filename}): got {w}x{h}, expected {expected_px}x{expected_px}")
    chunks.append(ostype + struct.pack(">I", 8 + len(payload)) + payload)

body = b"".join(chunks)
with open(out_path, "wb") as f:
    f.write(b"icns" + struct.pack(">I", 8 + len(body)) + body)
PY_ICNS
rm -rf "${ICONSET_DIR}"

cat > "${APP_BUNDLE}/Contents/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>ru</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_DISPLAY_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon.icns</string>
    <key>CFBundleIdentifier</key>
    <string>com.xomekl.optimize-gallery</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_DISPLAY_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${APP_BUILD}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

xattr -cr "${APP_BUNDLE}" || true
codesign --force --sign - "${APP_BUNDLE}"
touch "${APP_BUNDLE}"

echo "Done: ${APP_BUNDLE}"
