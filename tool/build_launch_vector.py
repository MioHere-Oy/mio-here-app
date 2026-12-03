"""Convert the supplied monochrome logo to native vector resources.

Only traces the owned logo silhouette; no image generation or production keys.
The transparent vector avoids the system splash icon's opaque bitmap rectangle.
"""
from pathlib import Path
import cv2
import numpy as np
import pymupdf

root=Path(__file__).resolve().parents[1]
image=cv2.imread(str(root/'assets/branding/miohere-logo.png'))
mask=(cv2.cvtColor(image,cv2.COLOR_BGR2GRAY)<80).astype(np.uint8)*255
contours,_=cv2.findContours(mask,cv2.RETR_EXTERNAL,cv2.CHAIN_APPROX_SIMPLE)
contours=[cv2.approxPolyDP(c,.55,True) for c in contours if cv2.contourArea(c)>100]
assert len(contours)==11,'Unexpected logo silhouette; inspect before replacing resources'
paths=[]
for contour in contours:
    points=contour[:,0,:].tolist()
    paths.append('M'+','.join(map(str,points[0]))+''.join('L'+','.join(map(str,p)) for p in points[1:])+'Z')
traced=np.zeros_like(mask);cv2.drawContours(traced,contours,-1,255,cv2.FILLED)
iou=np.count_nonzero((traced>0)&(mask>0))/np.count_nonzero((traced>0)|(mask>0))
assert iou>.995,'Vector differs from the supplied logo'
svg='<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1536 1024">'+''.join(f'<path fill="#000000" d="{p}"/>' for p in paths)+'</svg>\n'
(root/'assets/branding/miohere-logo.svg').write_text(svg,encoding='utf-8')
vector='<?xml version="1.0" encoding="utf-8"?>\n<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="288dp" android:height="288dp" android:viewportWidth="1536" android:viewportHeight="1536"><group android:pivotX="768" android:pivotY="512" android:scaleX="0.972222" android:scaleY="0.972222" android:translateY="256">'+''.join(f'<path android:fillColor="#000000" android:pathData="{p}"/>' for p in paths)+'</group></vector>\n'
(root/'android/app/src/main/res/drawable/miohere_launch_vector.xml').write_text(vector,encoding='utf-8')
target=root/'ios/Runner/Assets.xcassets/MioHereLaunch.imageset/miohere-launch.pdf'
square='<svg xmlns="http://www.w3.org/2000/svg" width="288" height="288" viewBox="0 0 1536 1536"><g transform="translate(0,256)">'+''.join(f'<path fill="#000000" d="{p}"/>' for p in paths)+'</g></svg>'
with pymupdf.open(stream=square.encode(),filetype='svg') as document:target.write_bytes(document.convert_to_pdf())
print(f'Generated transparent Android/SVG/iOS vectors; logo silhouette overlap {iou:.4%}')
