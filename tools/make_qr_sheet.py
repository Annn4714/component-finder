#!/usr/bin/env python3
"""生成 1..N 格位的二维码打印页（PDF + 单张 PNG）。

用法：
    pip install qrcode pillow
    python make_qr_sheet.py --count 132 --out qr_sheet.pdf

每个二维码内容就是格子号（如 "12"），App 扫码后自动解析并点亮对应格位。
"""

import argparse
from pathlib import Path

import qrcode
from PIL import Image, ImageDraw, ImageFont

CELL_MM = 26          # 每个标签的边长（mm）
MARGIN_MM = 6
COLS = 6
DPI = 300
MM = DPI / 25.4


def label_image(number: int, size_px: int) -> Image.Image:
    qr = qrcode.QRCode(
        version=None,
        error_correction=qrcode.constants.ERROR_CORRECT_M,
        box_size=10,
        border=2,
    )
    qr.add_data(str(number))
    qr.make(fit=True)
    qr_img = qr.make_image(fill_color="black", back_color="white").convert("RGB")
    qr_img = qr_img.resize((size_px, size_px - int(6 * MM)), Image.NEAREST)

    canvas = Image.new("RGB", (size_px, size_px), "white")
    canvas.paste(qr_img, (0, 0))

    draw = ImageDraw.Draw(canvas)
    text = str(number)
    try:
        font = ImageFont.truetype(
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", int(4.2 * MM)
        )
    except OSError:
        font = ImageFont.load_default()

    box = draw.textbbox((0, 0), text, font=font)
    tw, th = box[2] - box[0], box[3] - box[1]
    draw.text(
        ((size_px - tw) / 2, size_px - th - int(1.4 * MM)),
        text,
        fill="black",
        font=font,
    )
    return canvas


def build_sheet(count: int, out_path: Path) -> None:
    cell = int(CELL_MM * MM)
    margin = int(MARGIN_MM * MM)
    rows_per_page = 10
    rows = (count + COLS - 1) // COLS

    pages = []
    for page_start in range(0, rows, rows_per_page):
        page_rows = min(rows_per_page, rows - page_start)
        page = Image.new(
            "RGB",
            (COLS * cell + margin * 2, page_rows * cell + margin * 2),
            "white",
        )
        for r in range(page_rows):
            for c in range(COLS):
                index = (page_start + r) * COLS + c
                if index >= count:
                    break
                number = index + 1
                img = label_image(number, cell - 6)
                page.paste(img, (margin + c * cell + 3, margin + r * cell + 3))
        pages.append(page)

    if len(pages) == 1:
        pages[0].save(out_path, "PDF", resolution=DPI)
    else:
        pages[0].save(out_path, "PDF", resolution=DPI, save_all=True, append_images=pages[1:])

    preview = out_path.with_suffix(".png")
    pages[0].save(preview)
    print(f"已生成 {len(pages)} 页，共 {count} 个标签")
    print(f"PDF: {out_path}")
    print(f"预览: {preview}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--count", type=int, default=132, help="格位总数")
    parser.add_argument("--out", type=str, default="qr_sheet.pdf", help="输出 PDF 路径")
    args = parser.parse_args()
    build_sheet(args.count, Path(args.out))


if __name__ == "__main__":
    main()
