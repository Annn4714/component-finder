#include "charlieplex.h"

void Charlieplex::begin() {
  releaseAll();
  _count = 0;
  _cursor = 0;
}

void Charlieplex::releaseAll() {
  for (uint8_t i = 0; i < LED_PIN_COUNT; i++) {
    pinMode(LED_PINS[i], INPUT);  // 高阻态，灯不亮也不串亮
  }
}

void Charlieplex::decode(uint16_t id, uint8_t &anode, uint8_t &cathode) {
  const uint8_t stride = LED_PIN_COUNT - 1;
  const uint8_t a = id / stride;
  const uint8_t k = id % stride;
  const uint8_t b = (k >= a) ? (k + 1) : k;
  anode = a;
  cathode = b;
}

void Charlieplex::show(const uint16_t *ids, size_t count) {
  if (count > MAX_LIT) count = MAX_LIT;
  _count = 0;
  for (size_t i = 0; i < count; i++) {
    if (ids[i] < SLOT_COUNT) {
      _active[_count++] = ids[i];
    }
  }
  _cursor = 0;
  _lastTick = 0;  // 下一轮 tick 立刻刷新
}

void Charlieplex::clear() {
  _count = 0;
  releaseAll();
}

void Charlieplex::tick() {
  if (_count == 0) return;

  const uint32_t now = micros();
  if (_lastTick != 0 && (now - _lastTick) < 400) return;
  _lastTick = now;

  releaseAll();

  const uint16_t id = _active[_cursor];
  _cursor = (_cursor + 1) % _count;

  uint8_t a = 0, b = 0;
  decode(id, a, b);

  pinMode(LED_PINS[a], OUTPUT);
  digitalWrite(LED_PINS[a], HIGH);
  pinMode(LED_PINS[b], OUTPUT);
  digitalWrite(LED_PINS[b], LOW);
}
