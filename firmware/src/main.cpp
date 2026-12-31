#include <Arduino.h>
#include <ArduinoJson.h>
#include <LittleFS.h>
#include <Preferences.h>
#include <WebServer.h>
#include <WiFi.h>

#include "charlieplex.h"
#include "config.h"
#include "store.h"

WebServer server(80);
Charlieplex leds;
PartStore store;
Preferences prefs;

static uint16_t g_litSlot = 0;
static bool g_lit = false;
static uint32_t g_litUntil = 0;
static uint32_t g_bootMs = 0;

// 运行时 Wi-Fi 配置（存在 NVS，掉电和烧程序都不丢）
static String g_ssid;
static String g_pass;

static void loadWifiConfig() {
  prefs.begin("wifi", true);
  g_ssid = prefs.getString("ssid", "");
  g_pass = prefs.getString("pass", "");
  prefs.end();
  if (g_ssid.isEmpty()) {
    g_ssid = WIFI_SSID;
    g_pass = WIFI_PASS;
  }
}

static void saveWifiConfig(const String &ssid, const String &pass) {
  prefs.begin("wifi", false);
  prefs.putString("ssid", ssid);
  prefs.putString("pass", pass);
  prefs.end();
}

// ---------------- 灯控制 ----------------

static void lightSlot(uint16_t slot, uint32_t ms) {
  if (slot >= SLOT_COUNT) return;

  const uint16_t ids[1] = {slot};
  leds.show(ids, 1);

  g_litSlot = slot;
  g_lit = true;
  g_litUntil = millis() + (ms == 0 ? DEFAULT_LIGHT_MS : ms);
}

// 点亮一组格位（扫码归位时可能一次亮多个）
static void lightSlots(const uint16_t *slots, size_t count, uint32_t ms) {
  if (count == 0 || count > MAX_LIT) return;
  leds.show(slots, count);
  g_litSlot = slots[0];
  g_lit = true;
  g_litUntil = millis() + (ms == 0 ? DEFAULT_LIGHT_MS : ms);
}

static void allOff() {
  leds.clear();
  g_lit = false;
}

// ---------------- 工具 ----------------

static void sendJson(int code, const String &body) {
  server.sendHeader("Cache-Control", "no-store");
  server.send(code, "application/json; charset=utf-8", body);
}

static void sendOk(const char *extraKey = nullptr, const String &extraVal = "") {
  JsonDocument doc;
  doc["ok"] = true;
  if (extraKey) doc[extraKey] = extraVal;
  String out;
  serializeJson(doc, out);
  sendJson(200, out);
}

static void sendError(int code, const char *msg) {
  JsonDocument doc;
  doc["ok"] = false;
  doc["error"] = msg;
  String out;
  serializeJson(doc, out);
  sendJson(code, out);
}

// ---------------- 路由 ----------------

static void handleState() {
  JsonDocument doc;
  doc["ip"] = WiFi.localIP().toString();
  doc["ssid"] = WiFi.SSID();
  doc["rssi"] = WiFi.RSSI();
  doc["uptime"] = (millis() - g_bootMs) / 1000;
  doc["slots"] = SLOT_COUNT;
  doc["parts"] = store.all().size();
  doc["lit"] = g_lit ? (int)g_litSlot : -1;
  String out;
  serializeJson(doc, out);
  sendJson(200, out);
}

static void handleListParts() {
  const String q = server.hasArg("q") ? server.arg("q") : String();
  const std::vector<Part> list = store.search(q);

  JsonDocument doc;
  JsonArray arr = doc.to<JsonArray>();
  for (const Part &p : list) {
    JsonObject o = arr.add<JsonObject>();
    o["id"] = p.id;
    o["name"] = p.name;
    o["spec"] = p.spec;
    o["note"] = p.note;
    o["slot"] = p.slot;
    o["qty"] = p.qty;
  }
  String out;
  serializeJson(doc, out);
  sendJson(200, out);
}

static void handleUpsertPart() {
  JsonDocument doc;
  if (deserializeJson(doc, server.arg("plain"))) return sendError(400, "bad json");

  Part p;
  p.id = doc["id"].as<String>();
  p.name = doc["name"].as<String>();
  p.spec = doc["spec"].as<String>();
  p.note = doc["note"].as<String>();
  p.slot = doc["slot"].as<uint16_t>();
  p.qty = doc["qty"].as<int>();

  if (p.name.isEmpty()) return sendError(400, "name required");
  if (p.slot >= SLOT_COUNT) return sendError(400, "slot out of range");

  if (!store.upsert(p)) return sendError(500, "save failed");
  sendOk();
}

static void handleDeletePart() {
  JsonDocument doc;
  if (deserializeJson(doc, server.arg("plain"))) return sendError(400, "bad json");
  const String id = doc["id"].as<String>();
  if (id.isEmpty()) return sendError(400, "id required");
  store.remove(id);
  sendOk();
}

static void handleLight() {
  JsonDocument doc;
  if (deserializeJson(doc, server.arg("plain"))) return sendError(400, "bad json");

  const uint32_t ms = doc["ms"] | DEFAULT_LIGHT_MS;

  // 支持单格和多格两种写法
  if (doc["slots"].is<JsonArray>()) {
    uint16_t ids[MAX_LIT];
    uint8_t n = 0;
    for (JsonVariant v : doc["slots"].as<JsonArray>()) {
      if (n >= MAX_LIT) break;
      ids[n++] = v.as<uint16_t>();
    }
    lightSlots(ids, n, ms);
  } else {
    lightSlot(doc["slot"].as<uint16_t>(), ms);
  }

  sendOk("slot", String(g_litSlot));
}

static void handleLightOff() {
  allOff();
  sendOk();
}

static void handleExport() {
  sendJson(200, store.toJson());
}

static void handleImport() {
  if (!store.replaceAll(server.arg("plain"))) return sendError(400, "bad json");
  sendOk();
}

static void handleGetWifi() {
  JsonDocument doc;
  doc["ssid"] = g_ssid;
  doc["static"] = (g_ssid == WIFI_SSID);
  String out;
  serializeJson(doc, out);
  sendJson(200, out);
}

static void handleSetWifi() {
  JsonDocument doc;
  if (deserializeJson(doc, server.arg("plain"))) return sendError(400, "bad json");

  const String ssid = doc["ssid"].as<String>();
  String pass = doc["pass"].as<String>();
  if (ssid.isEmpty()) return sendError(400, "ssid required");
  if (pass.isEmpty()) pass = g_pass;  // 密码留空表示沿用原来的

  saveWifiConfig(ssid, pass);
  sendOk("reboot", "1");
  delay(600);
  ESP.restart();
}

static void handleReboot() {
  allOff();
  sendOk("reboot", "1");
  delay(400);
  ESP.restart();
}

static void handleIndex() {
  File f = LittleFS.open("/index.html", "r");
  if (!f) {
    server.send(500, "text/plain; charset=utf-8", "网页后台未上传，请执行 Upload Filesystem Image");
    return;
  }
  server.streamFile(f, "text/html; charset=utf-8");
  f.close();
}

static void handleNotFound() {
  if (server.method() == HTTP_GET && LittleFS.exists(server.uri())) {
    File f = LittleFS.open(server.uri(), "r");
    server.streamFile(f, "text/plain");
    f.close();
    return;
  }
  sendError(404, "not found");
}

// ---------------- 启动 ----------------

static bool waitConnected(uint32_t timeoutMs) {
  const uint32_t deadline = millis() + timeoutMs;
  while (WiFi.status() != WL_CONNECTED && millis() < deadline) {
    delay(400);
    Serial.print(".");
  }
  return WiFi.status() == WL_CONNECTED;
}

static void connectWiFi() {
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);  // 关省电，降低响应延迟

  // 只有连回出厂配置里那个网络时才用固定 IP；换过 Wi-Fi 就用 DHCP，避免网段不对失联
  const bool useStatic = (g_ssid == WIFI_SSID);
  if (useStatic) {
    WiFi.config(STATIC_IP, GATEWAY, SUBNET, DNS1);
  }

  Serial.printf("连接 Wi-Fi: %s%s", g_ssid.c_str(), useStatic ? "（固定 IP）" : "（DHCP）");
  WiFi.begin(g_ssid.c_str(), g_pass.c_str());
  const bool ok = waitConnected(20000);
  Serial.println();

  if (ok) {
    Serial.print("已连接，地址: http://");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("Wi-Fi 连接失败，检查 SSID/密码；可在网页设置里重新配置");
  }
}

void setup() {
  Serial.begin(115200);
  delay(200);
  g_bootMs = millis();

  leds.begin();
  allOff();  // 上电后所有灯保持熄灭，只有搜索才点亮

  if (!LittleFS.begin(true)) {
    Serial.println("LittleFS 挂载失败");
  }
  store.begin();

  loadWifiConfig();

  connectWiFi();

  server.on("/", HTTP_GET, handleIndex);
  server.on("/api/state", HTTP_GET, handleState);
  server.on("/api/parts", HTTP_GET, handleListParts);
  server.on("/api/parts", HTTP_POST, handleUpsertPart);
  server.on("/api/parts/delete", HTTP_POST, handleDeletePart);
  server.on("/api/light", HTTP_POST, handleLight);
  server.on("/api/light/off", HTTP_POST, handleLightOff);
  server.on("/api/export", HTTP_GET, handleExport);
  server.on("/api/import", HTTP_POST, handleImport);
  server.on("/api/wifi", HTTP_GET, handleGetWifi);
  server.on("/api/wifi", HTTP_POST, handleSetWifi);
  server.on("/api/reboot", HTTP_POST, handleReboot);
  server.onNotFound(handleNotFound);

  server.begin();
  Serial.println("HTTP 服务已启动（80 端口）");
}

void loop() {
  server.handleClient();
  leds.tick();

  if (g_lit && (int32_t)(millis() - g_litUntil) >= 0) {
    allOff();
  }

  // 掉线自动重连
  static uint32_t lastCheck = 0;
  if (millis() - lastCheck > 5000) {
    lastCheck = millis();
    if (WiFi.status() != WL_CONNECTED) {
      Serial.println("Wi-Fi 掉线，重连中…");
      WiFi.disconnect();
      WiFi.begin(WIFI_SSID, WIFI_PASS);
    }
  }
}
