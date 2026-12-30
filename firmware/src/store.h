#pragma once

#include <Arduino.h>
#include <vector>

#include "config.h"

struct Part {
  String id;
  String name;
  String spec;
  String note;
  uint16_t slot = 1;
  int qty = 0;
};

// 元件数据库，存成 LittleFS 里的一个 JSON 文件。
// 手机 App 和网页后台读的是同一份数据，不存在两边不同步的问题。
class PartStore {
 public:
  bool begin();

  const std::vector<Part> &all() const { return _parts; }

  // 名称/规格/备注 模糊匹配（不区分大小写）
  std::vector<Part> search(const String &q) const;

  // id 为空则新建，否则更新
  bool upsert(Part p);

  bool remove(const String &id);

  bool save();

  String toJson() const;

  // 用外部 JSON 数组整体覆盖（导入备份用）
  bool replaceAll(const String &json);

 private:
  std::vector<Part> _parts;
};
