"""Read score fields from the supported 百里 v5.0 image layouts."""

from io import BytesIO
import json
import math
from pathlib import Path
import re
from statistics import median

import cv2
import numpy as np
from PIL import Image


SCORE_AXES = (
    ("output", "输出"),
    ("speed", "速度"),
    ("opener", "一速"),
    ("bruiser", "半肉"),
    ("utility", "双效"),
    ("tank", "坦克"),
)
SCORE_FIELDS = (("total", "总分"), *SCORE_AXES)
SCORE_NUMBER = re.compile(r"(?:0|[1-9][0-9]{0,8})")
RECOGNITION_VERSION = 3

_ASSETS = Path(__file__).with_name("assets") / "score-ocr"
_CHART_CENTER_BY_SIZE = {(890, 1189): 507, (890, 1190): 507, (890, 1197): 511}
_LAYOUT_WIDTH = 890
_LAYOUT_HEIGHT_TOLERANCE = 5
_CENTER_X = 445
_CONFIDENCE = 0.92
_CANDIDATE_CONFIDENCE = 0.72
_POINT_TOLERANCE = 3
_HALF_ROOT_THREE = math.sqrt(3) / 2
_DIRECTIONS = np.array([
    (-0.5, -_HALF_ROOT_THREE), (0.5, -_HALF_ROOT_THREE), (1, 0),
    (0.5, _HALF_ROOT_THREE), (-0.5, _HALF_ROOT_THREE), (-1, 0),
])


class ScoreRecognizer:
    def __init__(self):
        # The application already ships OpenCV. Use only the PP-OCR recognizer;
        # the location of the total, the marks and the ticks supplies the crops.
        weights = (_ASSETS / "PP-OCRv6_rec_small.onnx").read_bytes()
        self._network = cv2.dnn.readNetFromONNX(np.frombuffer(weights, dtype=np.uint8))
        self._symbols = json.loads((_ASSETS / "symbols.json").read_text(encoding="utf-8"))

    def read_score(self, image_path):
        values, candidates = {}, {}
        with Image.open(BytesIO(image_path.read_bytes())) as source:
            image = source.convert("RGB")
        layout = self._read_layout(image)
        if layout is None:
            return {"values": values, "candidates": candidates, "issue": "layout"}
        pixels, center_y = layout

        legacy = center_y == 507
        band = pixels[29:133, 275:621] if legacy else pixels[35:124, 300:606]
        larger_band = pixels[27:134, 268:629] if legacy else pixels[32:127, 291:614]
        # All v5 totals use orange artwork. Avoid reading unrelated text when
        # an image with the same dimensions uses an alternate layout.
        blue, _, red = cv2.split(band)
        if np.count_nonzero(red.astype(np.int16) - blue > 65) >= 120:
            total, confirmed = self._read_digits(band, larger_band)
            if total is not None:
                (values if confirmed else candidates)["total"] = total

        scale = self._read_chart_scale(pixels, center_y)
        for (key, _), markers in zip(SCORE_AXES, _axis_markers(pixels, center_y)):
            if len(markers) != 1:
                continue
            x, y, radius = markers[0]
            left = x - 33
            if key == "opener" and radius < 48:
                # The zero label at the chart center can touch the crop.
                left = max(left, round((x + _CENTER_X) / 2))
            primary = pixels[y-45:y-10, left:x+34] if legacy else pixels[y-40:y-9, left:x+34]
            value, confirmed = self._read_digits(primary, pixels[y-42:y-8, max(left, x-30):x+31])
            if value is None:
                continue
            error = abs(radius - value * scale) if scale is not None else None
            if confirmed and error is not None and error <= _POINT_TOLERANCE:
                values[key] = value
            elif error is None or error <= _POINT_TOLERANCE * 2:
                candidates[key] = value
        issue = ""
        if not values and not candidates:
            issue = "unreadable"
        elif scale is None and any(key != "total" for key in candidates):
            issue = "chart_scale"
        elif len(values) < len(SCORE_FIELDS):
            issue = "partial"
        return {"values": values, "candidates": candidates, "issue": issue}

    def _read_layout(self, image):
        layout = self._match_layout(image)
        if layout is not None:
            return layout
        bounds = _card_bounds(image)
        return self._match_layout(image.crop(bounds)) if bounds is not None else None

    def _match_layout(self, image):
        size = _layout_size(*image.size)
        if size is None:
            return None
        if image.size != size:
            image = image.resize(size, Image.Resampling.BICUBIC)
        pixels = cv2.cvtColor(np.asarray(image), cv2.COLOR_RGB2BGR)
        title, confidence = self._read(pixels[151:197, 378:512], 3)
        if "".join(title.split()).lower() != "百里战力v5.0" or confidence < _CONFIDENCE:
            return None
        return pixels, _CHART_CENTER_BY_SIZE[size]

    def _read(self, crop, factor):
        scaled = cv2.resize(crop, None, fx=factor, fy=factor, interpolation=cv2.INTER_CUBIC)
        height, width = scaled.shape[:2]
        row_width = math.ceil(48 * width / height)
        text = cv2.resize(scaled, (row_width, 48)).astype(np.float32)
        tensor = np.zeros((1, 3, 48, max(320, row_width)), dtype=np.float32)
        tensor[0, :, :, :row_width] = text.transpose(2, 0, 1) / 127.5 - 1
        self._network.setInput(tensor)
        scores = self._network.forward()[0]
        indices = scores.argmax(axis=1)
        selected = (indices != np.r_[0, indices[:-1]]) & (indices != 0)
        if not np.any(selected):
            return "", 0.0
        result = "".join(self._symbols[index] for index in indices[selected])
        return result.strip(), float(scores[selected, indices[selected]].mean())

    def _read_digits(self, primary, secondary):
        gray = cv2.cvtColor(secondary, cv2.COLOR_BGR2GRAY)
        contrast = cv2.normalize(gray, None, 0, 255, cv2.NORM_MINMAX)
        first, first_confidence = self._read(primary, 2)
        second, second_confidence = self._read(cv2.cvtColor(contrast, cv2.COLOR_GRAY2BGR), 3)
        low, high = sorted((first_confidence, second_confidence))
        if first == second and SCORE_NUMBER.fullmatch(first) and high >= _CONFIDENCE and low >= _CANDIDATE_CONFIDENCE:
            return int(first), low >= _CONFIDENCE
        return None, False

    def _read_chart_scale(self, pixels, center_y):
        # Estimate pixels per score unit from the ticks. This stays independent
        # of the six data labels, and works when several labels overlap at zero.
        left_edge = 454
        strip = cv2.cvtColor(pixels[center_y+5:center_y+19, left_edge:732], cv2.COLOR_BGR2GRAY)
        columns = np.flatnonzero(np.any(strip < 155, axis=0))
        groups = np.split(columns, np.flatnonzero(np.diff(columns) > 3) + 1)
        ratios = []
        for group in groups:
            if not len(group) or not 3 <= group[-1] - group[0] + 1 <= 24:
                continue
            left, right = int(group[0]), int(group[-1])
            tick = strip[:, max(0, left - 2):right + 3]
            padded = cv2.copyMakeBorder(tick, 5, 5, 8, 8, cv2.BORDER_CONSTANT, value=255)
            label, confidence = self._read(cv2.cvtColor(padded, cv2.COLOR_GRAY2BGR), 4)
            if confidence >= _CONFIDENCE and SCORE_NUMBER.fullmatch(label) and label != "0":
                radius = left_edge + (left + right) / 2 - _CENTER_X
                ratios.append(radius / int(label))
        if len(ratios) < 3:
            return None
        estimate = median(ratios)
        consistent = [ratio for ratio in ratios if abs(ratio - estimate) <= estimate * 0.05]
        return median(consistent) if len(consistent) >= 3 else None


def _layout_size(width, height):
    scaled_height = height * _LAYOUT_WIDTH / width
    size = min(_CHART_CENTER_BY_SIZE, key=lambda size: abs(size[1] - scaled_height))
    return size if abs(size[1] - scaled_height) <= _LAYOUT_HEIGHT_TOLERANCE else None


def _card_bounds(image):
    """Find a nearly full-size score card in a screenshot with visible margins."""
    gray = image.convert("L")
    gray.thumbnail((1600, 1600), Image.Resampling.LANCZOS)
    contours, _ = cv2.findContours(np.uint8(np.asarray(gray) < 240), cv2.RETR_EXTERNAL,
                                   cv2.CHAIN_APPROX_SIMPLE)
    for contour in sorted(contours, key=cv2.contourArea, reverse=True):
        x, y, width, height = cv2.boundingRect(contour)
        if width < gray.width * 0.84 or height < gray.height * 0.84:
            continue
        if (width, height) == gray.size or cv2.contourArea(contour) < width * height * 0.9:
            continue
        scale_x, scale_y = image.width / gray.width, image.height / gray.height
        bounds = (round(x * scale_x), round(y * scale_y),
                  round((x + width) * scale_x), round((y + height) * scale_y))
        if _layout_size(bounds[2] - bounds[0], bounds[3] - bounds[1]) is not None:
            return bounds
    return None


def _axis_markers(pixels, center_y):
    # The enclosed light interior of the blue ring survives the adjacent lines.
    left, top = 150, 220
    area = pixels[top:823, left:740]
    blue, green, red = (channel.astype(np.int16) for channel in cv2.split(area))
    mask = np.uint8((blue - red > 72) & (green - red > 35) & (blue > 133)) * 255
    mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
    contours, _ = cv2.findContours(mask, cv2.RETR_LIST, cv2.CHAIN_APPROX_SIMPLE)
    markers = [[] for _ in SCORE_AXES]
    for contour in contours:
        x, y, width, height = cv2.boundingRect(contour)
        if not (9 <= width <= 17 and 9 <= height <= 17 and 0.8 <= width / height <= 1.25):
            continue
        if cv2.contourArea(contour) < 55:
            continue
        x += left + (width - 1) / 2
        y += top + (height - 1) / 2
        offset = np.array((x - _CENTER_X, y - center_y))
        distances = _DIRECTIONS @ offset
        axis = int(distances.argmax())
        radius = float(distances[axis])
        if radius > 8 and np.linalg.norm(offset - radius * _DIRECTIONS[axis]) <= 4:
            markers[axis].append((round(x), round(y), radius))
    return markers
