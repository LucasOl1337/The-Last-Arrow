// Helpers for baking the archer poses. Screen angles grow clockwise, y=0 is
// the soles. Nothing in this file (including the SVG rasterizer) runs in-game.
export const add = ([x,y],[u,v]) => [x+u,y+v];
export const mix = ([x,y],[u,v],t) => [x+(u-x)*t,y+(v-y)*t];
export const at = (p,a,d,h=0) => add(p,[Math.cos(a)*d-Math.sin(a)*h, Math.cos(a)*h+Math.sin(a)*d]);
export const angle = ([x,y],[u,v]) => Math.atan2(v-y,u-x);
export const turn = (p,a,body) => '<g transform="translate('+p.join(' ')+') rotate('+(a*180/Math.PI)+')">'+body+'</g>';
export const path = (d,color='none',line='none',w=1) =>
  '<path d="'+d+'" fill="'+color+'" stroke="'+line+'" stroke-width="'+w+'"/>';
export const oval = ([x,y],rx,ry,c,s='none',w=1) =>
  '<ellipse cx="'+x+'" cy="'+y+'" rx="'+rx+'" ry="'+ry+'" fill="'+c+'" stroke="'+s+'" stroke-width="'+w+'"/>';
export const line = (pts,c,w=1) => path('M'+pts.join(' L'),'none',c,w);
export const poly = (pts,c,s='none',w=1) => path('M'+pts.join(' L')+' Z',c,s,w);
export const ink='#130f26';
export const elevations = [['',0],['_high',-Math.PI/4],['_up',-Math.PI/2],['_low',Math.PI/4],['_down',Math.PI/2]];

// Find one of the two possible elbow/knee positions for a planted extremity.
export function hinge(base,tip,a,b,side) {
  const length = Math.min(a+b,Math.max(.001, Math.hypot(tip[0]-base[0],tip[1]-base[1])));
  const x = (a*a-b*b+length*length)/(2*length);
  return at(base,angle(base,tip),x,side*Math.sqrt(Math.max(0,a*a-x*x)));
}

export async function raster(sharp,body,grounded=false) {
  const width=216, height=180, x=108, y=138;
  const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="'+width+'" height="'+height+
    '" viewBox="-108 -138 216 180" stroke-linejoin="round" stroke-linecap="round">'+body+'</svg>';
  const data = await sharp(Buffer.from(svg)).ensureAlpha().raw().toBuffer();
  for (let k=0;k<data.length;k+=4) {
    if (data[k+3]<95 || (grounded && k>=y*width*4)) {
      data.fill(0,k,k+4);
      continue;
    }
    for (let i=0;i<3;i++) data[k+i]=Math.round(data[k+i]*31/255)*255/31;
    data[k+3]=255;
  }
  return {width,height,x,y,data};
}
