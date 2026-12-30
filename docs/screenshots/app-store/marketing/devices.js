// Coordinates are in each original 1024 × 1536 studio plate. Extend the
// straight edges to meet at four virtual corners, then mask the curved glass.
const plates = {
  today: {
    corners: [[208, 16], [716, 80], [855, 1174], [358, 1216]],
    glass: 'M220 107 Q214 20 293 30 L654 75 Q713 81 722 151 L844 1097 Q850 1169 795 1174 L433 1206 Q361 1209 350 1130 Z'
  },
  detail: {
    corners: [[192, 4], [853, 96], [864, 1495], [202, 1465]],
    glass: 'M197 122 Q196 10 288 21 L761 87 Q850 100 850 199 L859 1396 Q858 1492 771 1487 L314 1466 Q207 1461 205 1343 Z'
  },
  journey: {
    corners: [[166, 82], [723, 19], [849, 1206], [317, 1239]],
    glass: 'M182 163 Q175 81 249 75 L643 28 Q719 20 727 102 L838 1119 Q845 1202 775 1207 L390 1231 Q318 1235 308 1158 Z'
  }
};

// Map the four corners of an intact 1320 × 2868 capture onto the display plane.
// The browser projects the UI and the camera island together in one transform.
function project([[x0,y0], [x1,y1], [x2,y2], [x3,y3]]) {
  const ax = x1-x2, bx = x3-x2, cx = x0-x1+x2-x3;
  const ay = y1-y2, by = y3-y2, cy = y0-y1+y2-y3;
  const det = ax*by - bx*ay;
  const g = (cx*by-bx*cy)/det, h = (ax*cy-cx*ay)/det;
  return 'matrix3d(' + [
    (x1-x0+g*x1)/1320, (y1-y0+g*y1)/1320, 0, g/1320,
    (x3-x0+h*x3)/2868, (y3-y0+h*y3)/2868, 0, h/2868,
    0, 0, 1, 0, x0, y0, 0, 1
  ].join(',') + ')';
}

function device(frame) {
  const [name, x, y, scale, tilt] = frame.phone;
  const {corners, glass} = plates[name];
  return `<div class="device" style="left:${x}px;top:${y}px;transform:rotate(${tilt}deg) scale(${scale})">
    <img width="1024" height="1536" src="devices/${name}.png" alt="">
    <div class="glass" style="clip-path:path('${glass}')">
      <div class="display" style="transform:${project(corners)}">
        <img width="1320" height="2868" src="../raw/${frame.source}" alt="">
      </div>
    </div>
  </div>`;
}
