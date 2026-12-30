#pragma once

#include <Arduino.h>

// ---------- Wi-Fi ----------
#define WIFI_SSID "CMCC-mz5e"
#define WIFI_PASS "18235887753"

// 固定 IP，避免 DHCP 换地址导致 App 连不上
static const IPAddress STATIC_IP(192, 168, 1, 100);
static const IPAddress GATEWAY(192, 168, 1, 1);
static const IPAddress SUBNET(255, 255, 255, 0);
static const IPAddress DNS1(192, 168, 1, 1);

// ---------- 查理复用 LED ----------
// 12 个 GPIO -> 12*11 = 132 个灯位
static const uint8_t LED_PINS[] = {4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15};
static const uint8_t LED_PIN_COUNT = sizeof(LED_PINS) / sizeof(LED_PINS[0]);
static const uint16_t SLOT_COUNT = LED_PIN_COUNT * (LED_PIN_COUNT - 1);

// 一次点亮时默认持续时长（毫秒）
static const uint32_t DEFAULT_LIGHT_MS = 10000;

// 同时点亮的灯位上限（一个大盒子可能占多格）
static const uint8_t MAX_LIT = 16;
