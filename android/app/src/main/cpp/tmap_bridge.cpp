// App-owned adapter; upstream reader is preserved in third_party/tmap.
#include <jni.h>
#include <cstdio>
#include <cstring>
#include <memory>
#include <vector>
#include <chrono>
#include "tmap/reader.h"

namespace {
class File final : public tmap::RandomAccessFile {
 public:
  FILE* stream = nullptr; uint64_t length = 0;
  explicit File(const char* path) {
    stream = fopen(path, "rb");
    if (stream && fseeko(stream, 0, SEEK_END) == 0) {
      auto n = ftello(stream); if (n >= 0) length = uint64_t(n);
    }
  }
  ~File() override { if (stream) fclose(stream); }
  uint64_t size() const override { return length; }
  tmap::Status readAt(uint64_t off, uint8_t* out, size_t n) override {
    if (!stream || off > length || n > length - off || fseeko(stream, off, SEEK_SET)) return tmap::Status::IoError;
    return fread(out, 1, n, stream) == n ? tmap::Status::Ok : tmap::Status::IoError;
  }
};
struct Map {
  File file; tmap::Workspace workspace{}; tmap::Reader reader;
  explicit Map(const char* path): file(path), reader(workspace) {}
};
void fail(JNIEnv* e, const char* what) { e->ThrowNew(e->FindClass("java/lang/IllegalArgumentException"), what); }
Map* map(jlong h) { return reinterpret_cast<Map*>(h); }
}
extern "C" JNIEXPORT jlong JNICALL Java_org_ihere_ihere_1app_TmapNative_open(JNIEnv* e, jobject, jstring path) {
  auto chars = e->GetStringUTFChars(path, nullptr);
  auto m = std::make_unique<Map>(chars); e->ReleaseStringUTFChars(path, chars);
  if (m->reader.open(m->file) != tmap::Status::Ok) { fail(e, "Invalid or unsupported TMAP container"); return 0; }
  std::array<uint32_t,13> layers{};
  if (m->reader.layerCoverage(layers) != tmap::Status::Ok || !layers[0]) { fail(e, "TMAP has no supported OSM raster layer"); return 0; }
  return reinterpret_cast<jlong>(m.release());
}
extern "C" JNIEXPORT jdoubleArray JNICALL Java_org_ihere_ihere_1app_TmapNative_metadata(JNIEnv* e, jobject, jlong h) {
  auto& r=map(h)->reader; auto b=r.package().bounds; std::array<uint32_t,13> layers{}; r.layerCoverage(layers);
  int lo=0,hi=29; while(lo<29 && !(layers[0] & (1U<<lo))) ++lo; while(hi>lo && !(layers[0] & (1U<<hi))) --hi;
  double d[]={b.west/1e7,b.south/1e7,b.east/1e7,b.north/1e7,double(lo),double(hi),double(r.poiCount())};
  auto a=e->NewDoubleArray(7); e->SetDoubleArrayRegion(a,0,7,d); return a;
}
extern "C" JNIEXPORT jbyteArray JNICALL Java_org_ihere_ihere_1app_TmapNative_tile(JNIEnv* e,jobject,jlong h,jint z,jint x,jint y) {
  tmap::Tile tile{}; auto& r=map(h)->reader; int stored=z;
  auto s=r.lookupTile(1,stored,x,y,tile);
  while(s==tmap::Status::Missing && stored>0 && z-stored<8) { --stored; s=r.lookupTile(1,stored,x>>(z-stored),y>>(z-stored),tile); }
  if(s==tmap::Status::Missing) return nullptr;
  if(s!=tmap::Status::Ok) { fail(e,"Invalid TMAP tile index"); return nullptr; }
  std::vector<uint8_t> raw(tile.bytes);
  if(r.readTile(tile,raw.data(),raw.size())!=tmap::Status::Ok) { fail(e,"TMAP tile failed CRC validation"); return nullptr; }
  std::vector<uint8_t> rgba(256*256*4);
  if(tile.codec==2) rgba=std::move(raw);
  else for(size_t i=0;i<256*256;i++) {
    uint16_t v=uint16_t(raw[i*2]) | uint16_t(raw[i*2+1])<<8;
    rgba[i*4]=((v>>11)&31)*255/31; rgba[i*4+1]=((v>>5)&63)*255/63;
    rgba[i*4+2]=(v&31)*255/31; rgba[i*4+3]=255;
  }
  if(stored<z) {
    const int scale=1<<(z-stored); const int ox=(x%scale)*(256/scale),oy=(y%scale)*(256/scale);
    std::vector<uint8_t> enlarged(rgba.size());
    for(int py=0;py<256;py++) for(int px=0;px<256;px++) {
      const auto source=((oy+py/scale)*256+ox+px/scale)*4;
      const auto target=(py*256+px)*4;
      for(int c=0;c<4;c++) enlarged[target+c]=rgba[source+c];
    }
    rgba.swap(enlarged);
  }
  auto a=e->NewByteArray(rgba.size()); e->SetByteArrayRegion(a,0,rgba.size(),reinterpret_cast<jbyte*>(rgba.data())); return a;
}
// POI strings use standard UTF-8 byte arrays, avoiding JNI modified-UTF8 corruption.
extern "C" JNIEXPORT jobjectArray JNICALL Java_org_ihere_ihere_1app_TmapNative_pois(JNIEnv* e,jobject,jlong h,jdouble west,jdouble south,jdouble east,jdouble north,jbyteArray query) {
  struct Results { std::vector<tmap::Poi> rows; } result;
  auto visit=[](void* ctx,const tmap::Poi& p)->bool { auto& v=static_cast<Results*>(ctx)->rows; v.push_back(p); return v.size()<2048; };
  auto& r=map(h)->reader; tmap::Status status;
  if(query) {
    auto q=e->GetByteArrayElements(query,nullptr); auto bytes=e->GetArrayLength(query); tmap::SearchCursor cursor{};
    status=r.beginSearch(reinterpret_cast<char*>(q),bytes,tmap::SearchMode::Substring,cursor); e->ReleaseByteArrayElements(query,q,JNI_ABORT);
    auto search=[](void* ctx,const tmap::Poi& p,tmap::SearchMode)->bool { auto& v=static_cast<Results*>(ctx)->rows; for(auto& old:v) if(old.id==p.id) return true; v.push_back(p); return v.size()<160; };
    const auto deadline=std::chrono::steady_clock::now()+std::chrono::seconds(5);
    while(status==tmap::Status::Ok && !cursor.complete && result.rows.size()<160 && std::chrono::steady_clock::now()<deadline) {
      status=r.searchStep(cursor,256,search,&result); if(status==tmap::Status::More) status=tmap::Status::Ok;
    }
    if(status==tmap::Status::Ok && !cursor.complete && result.rows.size()<160) { fail(e,"Map search needs more time. Try a smaller offline map."); return nullptr; }
  } else {
    tmap::Bounds b{int32_t(west*1e7),int32_t(south*1e7),int32_t(east*1e7),int32_t(north*1e7)};
    status=r.queryBounds(b,visit,&result);
  }
  if(status!=tmap::Status::Ok && status!=tmap::Status::Cancelled) { fail(e,"TMAP POI query failed"); return nullptr; }
  auto array=e->NewObjectArray(result.rows.size(),e->FindClass("[B"),nullptr);
  for(size_t i=0;i<result.rows.size();i++) {
    auto& p=result.rows[i]; char prefix[320],category[128]{}; r.categoryName(p.category,category,sizeof(category)); snprintf(prefix,sizeof(prefix),"%llu\t%.7f\t%.7f\t%u\t%s\t",(unsigned long long)p.row,p.latitude/1e7,p.longitude/1e7,p.category,category);
    std::vector<uint8_t> text(prefix,prefix+strlen(prefix)); text.insert(text.end(),p.name,p.name+strlen(p.name));
    auto a=e->NewByteArray(text.size());e->SetByteArrayRegion(a,0,text.size(),reinterpret_cast<jbyte*>(text.data()));e->SetObjectArrayElement(array,i,a);e->DeleteLocalRef(a);
  } return array;
}
extern "C" JNIEXPORT void JNICALL Java_org_ihere_ihere_1app_TmapNative_close(JNIEnv*,jobject,jlong h) { delete map(h); }
