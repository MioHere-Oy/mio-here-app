// Render the original naive-icons 1.17.0 JSX trees as static SVG assets.
// Usage: node scripts/export_naive_icons.cjs PATH_TO_EXTRACTED_PACKAGE_DIST
const fs=require('fs'),Module=require('module'),path=require('path');
const load=Module._load,h=(type,props)=>({type,props});
Module._load=function(id,...rest){if(id==='react')return {forwardRef:fn=>fn};if(id==='react/jsx-runtime')return {jsx:h,jsxs:h};return load.call(this,id,...rest);};
const escape=s=>String(s).replace(/&/g,'&amp;').replace(/"/g,'&quot;').replace(/</g,'&lt;');
function xml(n){if(n==null||n===false)return '';if(Array.isArray(n))return n.map(xml).join('');if(typeof n!=='object')return escape(n);const p=n.props||{};const attrs=Object.entries(p).filter(([k,v])=>!['children','ref','key'].includes(k)&&v!==undefined&&v!==null&&typeof v!=='function').map(([k,v])=>` ${k==='viewBox'?k:k.replace(/[A-Z]/g,c=>'-'+c.toLowerCase())}="${escape(v)}"`).join('');return `<${n.type}${attrs}>${xml(p.children)}</${n.type}>`;}
fs.mkdirSync('assets/icons',{recursive:true});
for(const name of ['NoDataIcon','SearchIcon','BluetoothIcon','MapIcon','TagIcon','SettingsIcon','ChatIcon','UserIcon','BellIcon','UploadIcon','RadioTowerIcon']){const c=require(path.resolve(process.argv[2],name+'.js'));fs.writeFileSync('assets/icons/'+name+'.svg',xml(c[name]({})));}
