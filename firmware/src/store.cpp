#include "store.h"

#include <ArduinoJson.h>
#include <LittleFS.h>

static const char *kPath = "/parts.json";

static bool containsIgnoreCase(const String &haystack, const String &needle) {
  if (needle.isEmpty()) return true;
  String h = haystack;
  String n = needle;
  h.toLowerCase();
  n.toLowerCase();
  return h.indexOf(n) >= 0;
}

bool PartStore::begin() {
  _parts.clear();
  if (!LittleFS.exists(kPath)) return true;

  File f = LittleFS.open(kPath, "r");
  if (!f) return false;

  JsonDocument doc;
  const DeserializationError err = deserializeJson(doc, f);
  f.close();
  if (err) return false;

  for (JsonObject o : doc.as<JsonArray>()) {
    Part p;
    p.id = o["id"].as<String>();
    p.name = o["name"].as<String>();
    p.spec = o["spec"].as<String>();
    p.note = o["note"].as<String>();
    p.slot = o["slot"].as<uint16_t>();
    p.qty = o["qty"].as<int>();
    if (p.id.isEmpty()) p.id = String(millis()) + String(random(1000));
    if (p.slot >= SLOT_COUNT) p.slot = SLOT_COUNT ? SLOT_COUNT - 1 : 0;
    _parts.push_back(p);
  }
  return true;
}

std::vector<Part> PartStore::search(const String &q) const {
  std::vector<Part> out;
  for (const Part &p : _parts) {
    if (q.isEmpty() || containsIgnoreCase(p.name, q) || containsIgnoreCase(p.spec, q) ||
        containsIgnoreCase(p.note, q)) {
      out.push_back(p);
    }
  }
  return out;
}

bool PartStore::upsert(Part p) {
  if (p.name.isEmpty()) return false;

  if (!p.id.isEmpty()) {
    for (Part &existing : _parts) {
      if (existing.id == p.id) {
        existing = p;
        return save();
      }
    }
  }

  p.id = String(millis(), HEX) + String(random(0xFFFF), HEX);
  _parts.push_back(p);
  return save();
}

bool PartStore::remove(const String &id) {
  for (size_t i = 0; i < _parts.size(); i++) {
    if (_parts[i].id == id) {
      _parts.erase(_parts.begin() + i);
      return save();
    }
  }
  return false;
}

String PartStore::toJson() const {
  JsonDocument doc;
  JsonArray arr = doc.to<JsonArray>();
  for (const Part &p : _parts) {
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
  return out;
}

bool PartStore::save() {
  File f = LittleFS.open(kPath, "w");
  if (!f) return false;
  f.print(toJson());
  f.close();
  return true;
}

bool PartStore::replaceAll(const String &json) {
  JsonDocument doc;
  if (deserializeJson(doc, json)) return false;
  if (!doc.is<JsonArray>()) return false;

  _parts.clear();
  for (JsonObject o : doc.as<JsonArray>()) {
    Part p;
    p.id = o["id"].as<String>();
    p.name = o["name"].as<String>();
    p.spec = o["spec"].as<String>();
    p.note = o["note"].as<String>();
    p.slot = o["slot"].as<uint16_t>();
    p.qty = o["qty"].as<int>();
    if (p.name.isEmpty()) continue;
    if (p.id.isEmpty()) p.id = String(millis(), HEX) + String(random(0xFFFF), HEX);
    if (SLOT_COUNT && p.slot >= SLOT_COUNT) p.slot = SLOT_COUNT - 1;
    _parts.push_back(p);
  }
  return save();
}
