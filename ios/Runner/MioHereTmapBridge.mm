#import "MioHereTmapBridge.h"
#import <UIKit/UIKit.h>
#include "tmap/reader.h"
#include <cmath>
#include <climits>
#include <cstdio>
#include <map>
#include <memory>
#include <stdexcept>
#include <vector>
#include <chrono>

namespace {
class MapFile final : public tmap::RandomAccessFile {
  FILE *file = nullptr;
  uint64_t length = 0;
 public:
  explicit MapFile(const char *path) {
    file = fopen(path, "rb");
    if (file && !fseeko(file, 0, SEEK_END)) {
      auto size = ftello(file);
      if (size >= 0) length = uint64_t(size);
    }
  }
  ~MapFile() override { if (file) fclose(file); }
  uint64_t size() const override { return length; }
  tmap::Status readAt(uint64_t offset, uint8_t *out, size_t bytes) override {
    if (!file || offset > length || bytes > length - offset || fseeko(file, offset, SEEK_SET))
      return tmap::Status::IoError;
    return fread(out, 1, bytes, file) == bytes ? tmap::Status::Ok : tmap::Status::IoError;
  }
};
struct Map {
  MapFile file;
  tmap::Workspace workspace{};
  tmap::Reader reader;
  explicit Map(const char *path) : file(path), reader(workspace) {
    std::array<uint32_t, 13> layers{};
    if (reader.open(file) != tmap::Status::Ok ||
        reader.layerCoverage(layers) != tmap::Status::Ok || !layers[0])
      throw std::runtime_error("Invalid or unsupported TMAP raster map");
  }
};
int integer(NSDictionary *args, NSString *key, int low, int high) {
  id value = args[key];
  if (![value isKindOfClass:NSNumber.class] || !std::isfinite([value doubleValue]) ||
      [value doubleValue] != [value intValue] || [value intValue] < low || [value intValue] > high)
    throw std::runtime_error("Invalid map coordinates or handle");
  return [value intValue];
}
NSData *tile(Map &map, int z, int x, int y) {
  tmap::Tile entry{};
  int stored = z;
  auto status = map.reader.lookupTile(1, z, x, y, entry);
  while (status == tmap::Status::Missing && stored > 0 && z - stored < 8) {
    --stored;
    status = map.reader.lookupTile(1, stored, x >> (z - stored), y >> (z - stored), entry);
  }
  if (status == tmap::Status::Missing) return nil;
  if (status != tmap::Status::Ok) throw std::runtime_error("Invalid TMAP tile index");
  std::vector<uint8_t> raw(entry.bytes), rgba(256 * 256 * 4);
  if (map.reader.readTile(entry, raw.data(), raw.size()) != tmap::Status::Ok)
    throw std::runtime_error("TMAP tile failed CRC validation");
  if (entry.codec == 2 && raw.size() == rgba.size()) rgba.swap(raw);
  else if (entry.codec == 1 && raw.size() == 256 * 256 * 2) {
    for (size_t i = 0; i < 256 * 256; ++i) {
      auto v = uint16_t(raw[i * 2]) | uint16_t(raw[i * 2 + 1]) << 8;
      rgba[i * 4] = ((v >> 11) & 31) * 255 / 31;
      rgba[i * 4 + 1] = ((v >> 5) & 63) * 255 / 63;
      rgba[i * 4 + 2] = (v & 31) * 255 / 31;
      rgba[i * 4 + 3] = 255;
    }
  } else throw std::runtime_error("Unsupported TMAP tile encoding");
  if (stored < z) {
    int scale = 1 << (z - stored), ox = (x % scale) * (256 / scale), oy = (y % scale) * (256 / scale);
    std::vector<uint8_t> enlarged(rgba.size());
    for (int py = 0; py < 256; ++py) for (int px = 0; px < 256; ++px)
      for (int c = 0; c < 4; ++c)
        enlarged[(py * 256 + px) * 4 + c] = rgba[((oy + py / scale) * 256 + ox + px / scale) * 4 + c];
    rgba.swap(enlarged);
  }
  NSData *pixels = [NSData dataWithBytes:rgba.data() length:rgba.size()];
  CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)pixels);
  CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
  CGImageRef image = CGImageCreate(256, 256, 8, 32, 1024, color,
      kCGBitmapByteOrderDefault | kCGImageAlphaLast, provider, nullptr, false, kCGRenderingIntentDefault);
  NSData *png = image ? UIImagePNGRepresentation([UIImage imageWithCGImage:image]) : nil;
  if (image) CGImageRelease(image);
  CGColorSpaceRelease(color);
  CGDataProviderRelease(provider);
  if (!png) throw std::runtime_error("Could not decode TMAP tile");
  return png;
}
}

@implementation MioHereTmapBridge {
  dispatch_queue_t _queue;
  NSString *_bundledPath;
  std::map<int, std::unique_ptr<Map>> _maps;
  int _nextId;
}
+ (void)installWithMessenger:(NSObject<FlutterBinaryMessenger> *)messenger bundledMapPath:(NSString *)path {
  MioHereTmapBridge *owner = [[self alloc] init];
  owner->_queue = dispatch_queue_create("miohere.tmap", DISPATCH_QUEUE_SERIAL);
  owner->_bundledPath = path;
  owner->_nextId = 1;
  FlutterMethodChannel *channel = [FlutterMethodChannel methodChannelWithName:@"miohere/tmap" binaryMessenger:messenger];
  [channel setMethodCallHandler:^(FlutterMethodCall *call, FlutterResult result) {
    dispatch_async(owner->_queue, ^{
      @autoreleasepool {
        id value = nil;
        try {
          if (![call.arguments isKindOfClass:NSDictionary.class]) throw std::runtime_error("Missing map arguments");
          NSDictionary *args = call.arguments;
          if ([call.method isEqualToString:@"open"]) {
            NSString *path = args[@"path"];
            if (![path isKindOfClass:NSString.class]) throw std::runtime_error("Missing map path");
            if ([path isEqualToString:@"@bundled"]) path = owner->_bundledPath;
            if (!path.length) throw std::runtime_error("Bundled TMAP map is unavailable");
            auto map = std::make_unique<Map>(path.fileSystemRepresentation);
            auto b = map->reader.package().bounds;
            std::array<uint32_t, 13> layers{}; map->reader.layerCoverage(layers);
            int lo = 0, hi = 29;
            while (lo < 29 && !(layers[0] & (1U << lo))) ++lo;
            while (hi > lo && !(layers[0] & (1U << hi))) --hi;
            int key = owner->_nextId++;
            value = @{@"id": @(key), @"metadata": @[@(b.west / 1e7), @(b.south / 1e7),
              @(b.east / 1e7), @(b.north / 1e7), @(lo), @(hi), @(map->reader.poiCount())]};
            owner->_maps.emplace(key, std::move(map));
          } else {
            int key = integer(args, @"id", 1, INT_MAX);
            auto found = owner->_maps.find(key);
            if (found == owner->_maps.end()) throw std::runtime_error("Map has been closed");
            auto &reader = found->second->reader;
            if ([call.method isEqualToString:@"close"]) owner->_maps.erase(found);
            else if ([call.method isEqualToString:@"tile"]) {
              int z = integer(args, @"z", 0, 29);
              NSData *png = tile(*found->second, z, integer(args, @"x", 0, (1 << z) - 1), integer(args, @"y", 0, (1 << z) - 1));
              if (png) value = [FlutterStandardTypedData typedDataWithBytes:png];
            } else if ([call.method isEqualToString:@"pois"]) {
              NSArray *bounds = args[@"bounds"];
              if (![bounds isKindOfClass:NSArray.class] || bounds.count != 4) throw std::runtime_error("Invalid POI bounds");
              for (id n in bounds) if (![n isKindOfClass:NSNumber.class] || !std::isfinite([n doubleValue])) throw std::runtime_error("Invalid POI bounds");
              double west = [bounds[0] doubleValue], south = [bounds[1] doubleValue], east = [bounds[2] doubleValue], north = [bounds[3] doubleValue];
              if (west < -180 || east > 180 || south < -90 || north > 90 || west > east || south > north) throw std::runtime_error("Invalid POI bounds");
              std::vector<tmap::Poi> rows;
              tmap::Status status;
              id query = args[@"query"];
              if ([query isKindOfClass:NSString.class]) {
                NSData *text = [query dataUsingEncoding:NSUTF8StringEncoding];
                tmap::SearchCursor cursor{};
                status = reader.beginSearch((const char *)text.bytes, text.length, tmap::SearchMode::Substring, cursor);
                auto visit = [](void *ctx, const tmap::Poi &p, tmap::SearchMode) -> bool {
                  auto &v = *static_cast<std::vector<tmap::Poi> *>(ctx);
                  for (auto &old : v) if (old.id == p.id) return true;
                  v.push_back(p); return v.size() < 160;
                };
                const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
                while (status == tmap::Status::Ok && !cursor.complete && rows.size() < 160 && std::chrono::steady_clock::now() < deadline) {
                  status = reader.searchStep(cursor, 256, visit, &rows);
                  if (status == tmap::Status::More) status = tmap::Status::Ok;
                }
                if (status == tmap::Status::Ok && !cursor.complete && rows.size() < 160) throw std::runtime_error("Map search needs more time. Try a smaller offline map.");
              } else {
                auto visit = [](void *ctx, const tmap::Poi &p) -> bool {
                  auto &v = *static_cast<std::vector<tmap::Poi> *>(ctx); v.push_back(p); return v.size() < 2048;
                };
                status = reader.queryBounds({int32_t(west * 1e7), int32_t(south * 1e7), int32_t(east * 1e7), int32_t(north * 1e7)}, visit, &rows);
              }
              if (status != tmap::Status::Ok && status != tmap::Status::Cancelled) throw std::runtime_error("TMAP POI query failed");
              NSMutableArray *out = [NSMutableArray arrayWithCapacity:rows.size()];
              for (auto &p : rows) {
                char category[128]{}; reader.categoryName(p.category, category, sizeof(category));
                NSString *categoryName = [NSString stringWithUTF8String:category];
                NSString *name = [NSString stringWithUTF8String:p.name];
                if (!categoryName || !name) throw std::runtime_error("Invalid UTF-8 POI name");
                [out addObject:[NSString stringWithFormat:@"%llu\t%.7f\t%.7f\t%u\t%@\t%@",
                  (unsigned long long)p.row, p.latitude / 1e7, p.longitude / 1e7, p.category, categoryName, name]];
              }
              value = out;
            } else value = FlutterMethodNotImplemented;
          }
        } catch (const std::exception &error) {
          value = [FlutterError errorWithCode:@"TMAP" message:[NSString stringWithUTF8String:error.what()] details:nil];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ result(value); });
      }
    });
  }];
}
@end
