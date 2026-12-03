using System.Text.Json;
using System.Security.Cryptography;
using System.Text;
using TrailMateCenter.Maps;
using TrailMateCenter.Maps.Tmap;
var input=Path.GetFullPath(args[0]); var output=Path.GetFullPath(args[1]);
using var doc=JsonDocument.Parse(File.ReadAllText(Path.Combine(input,"manifest.json")));
using var builder=new TmapBuilder(input,512L*1024*1024);
foreach(var t in doc.RootElement.GetProperty("tiles").EnumerateArray()) builder.AddTile(1,t.GetProperty("z").GetInt32(),t.GetProperty("x").GetInt32(),t.GetProperty("y").GetInt32(),File.ReadAllBytes(Path.Combine(input,t.GetProperty("file").GetString()!)));
foreach(var p in doc.RootElement.GetProperty("pois").EnumerateArray()) {
 var id=SHA256.HashData(Encoding.UTF8.GetBytes(p.GetProperty("id").GetString()!)).Take(16).ToArray();
 builder.AddPlace(new TmapPlace(id,p.GetProperty("lat").GetDouble(),p.GetProperty("lon").GetDouble(),p.GetProperty("category").GetString()!,p.GetProperty("names").EnumerateArray().Select(n=>n.GetString()!).ToArray(),100));
}
var b=doc.RootElement.GetProperty("bounds").EnumerateArray().Select(v=>v.GetDouble()).ToArray();
string Metadata(string key,string fallback)=>doc.RootElement.TryGetProperty(key,out var value)?value.GetString()??fallback:fallback;
var area=new MapPackAreaSelection{Name=Metadata("name","Kunming"),Bounds=new GeoBounds(b[0],b[1],b[2],b[3])};
var result=builder.Complete(output,area,new TmapOptions{PackageKey=Metadata("package_key","miohere-kunming-offline-v1"),CountryCode=Metadata("country_code","CN"),AdminCode=Metadata("admin_code","CN-YN"),Series="miohere-osm",GenerateFontPacks=false,SourceCoverage=Metadata("coverage","OSM roads, water, parks and named places")});
Console.WriteLine(JsonSerializer.Serialize(result));
