#pragma once

#include <Arduino.h>

#include "config.h"

// 查理复用驱动器：n 个引脚驱动 n*(n-1) 颗 LED。
// 任意时刻只点亮一颗（多颗时按 400us 轮询，人眼看不到闪）。
class Charlieplex {
 public:
  void begin();

  // 设置当前要亮的灯位集合（会立即替换上一组）
  void show(const uint16_t *ids, size_t count);

  void clear();

  // 在 loop() 中高频调用，负责轮询刷新
  void tick();

  size_t activeCount() const { return _count; }

 private:
  static void decode(uint16_t id, uint8_t &anode, uint8_t &cathode);
  static void releaseAll();

  uint16_t _active[MAX_LIT] = {0};
  size_t _count = 0;
  size_t _cursor = 0;
  uint32_t _lastTick = 0;
};
