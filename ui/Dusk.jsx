import React, {useEffect,useRef} from "react";

// One small, deterministic print. Redraw only when the appearance changes.
function paint(canvas,night){
  const w=760,h=210,scale=2;
  canvas.width=w*scale;canvas.height=h*scale;
  const c=canvas.getContext("2d");
  c.scale(scale,scale);
  let seed=9376;
  const rnd=()=>((seed=Math.imul(1664525,seed)+1013904223>>>0)/4294967296);
  const ink=night?"#0e112e":"#252850";
  const sky=night?["#24234b","#5c548e","#a581ac","#ffc1a6"]:["#b2b9fb","#d9d3fc","#ffdcdb","#ffefc9"];
  const blend=(colors,a,b,x=false)=>{
    const g=x?c.createLinearGradient(a,0,b,0):c.createLinearGradient(0,a,0,b);
    colors.forEach((color,i)=>g.addColorStop(i/(colors.length-1),color));return g;
  };
  const dot=(x,y,r,color)=>{c.fillStyle=color;c.beginPath();c.arc(x,y,r,0,Math.PI*2);c.fill()};
  function line(x,y,u,v,color,width){
    c.beginPath();c.moveTo(x,y);c.lineTo(u,v);c.lineWidth=width;c.strokeStyle=color;c.stroke()
  }
  function star(x,y,r){
    c.save();c.translate(x,y);c.scale(r,r);
    c.fillStyle="#fffbde";c.fill(new Path2D("M0 -1 Q.05 -.08 .77 0 Q.06 .08 0 1 Q-.06 .08 -.77 0 Q-.06 -.08 0 -1"));c.restore();
  }
  c.fillStyle=blend(sky,0,144);c.fillRect(0,0,w,h);
  for(let i=0;i<125;i++)dot(305+rnd()*455,rnd()*113,rnd()*.88,"#fffbebaa");
  [[424,58,4],[702,25,4],[506,30,3.8],[630,67,3],[572,22,2.5],[368,85,3.8],[732,68,2]].forEach(t=>star(...t));
  const sx=534,sy=85;
  const glow=c.createRadialGradient(sx,sy,12,sx,sy,82);
  glow.addColorStop(0,"#ffdc96b3");glow.addColorStop(1,"#ffcb8500");
  dot(sx,sy,82,glow);dot(sx,sy,28,night?"#fff2d8":"#fffadc");
  for(let i=0;i<27;i++){
    const x=300+rnd()*500,y=44+rnd()*70;
    for(let j=0;j<7;j++)line(x-rnd()*50,y+j*.8,x+rnd()*20,y+j*.8,"#fff0dc30",.7)
  }
  function hills(ys,colors,rough){
    const points=[];
    let offset=0;
    c.beginPath();c.moveTo(0,h);
    for(let x=0;x<=w;x++){
      const q=x/w*(ys.length-1),i=Math.min(ys.length-2,Math.floor(q)),t=q-i;
      offset=offset*.77+(rnd()-.5)*rough;
      const y=ys[i]+(ys[i+1]-ys[i])*t+offset+Math.sin(x*.124)*1.25+Math.sin(x*.052)*2.4;
      points.push(y);c.lineTo(x,y);
    }
    c.lineTo(w,h);c.fillStyle=blend(colors,90,175);c.fill();return points;
  }
  const palette=night?["#857cb4","#625e9b","#454779","#27294f"]:["#c1b5e5","#a098d9","#7779bc","#484e8b"];
  hills([75,72,76,63,86,101,93,76,102,115,96,108,120,100,87,94,68],[palette[0],sky[2]],2);
  hills([64,80,90,93,110,121,117,94,102,125,126,137,118,104,115,99,83],[palette[1],palette[0]],1.5);
  const lake=night?["#d299ae","#6b6fa7","#353a73"]:["#ffdacb","#bbbce9","#848bd0"];
  c.fillStyle=blend(lake,135,210);c.fillRect(0,135,w,75);
  for(let i=0;i<525;i++){
    const y=rnd()*76+135,x=310+rnd()*422;
    line(x,y,x+2+rnd()*19,y,i%3?"#fffaef4a":"#615b9c26",.6)
  }
  for(let i=0;i<134;i++){
    const y=136+rnd()*73,x=sx+(rnd()-.5)*(18+(y-136)*.9);
    line(x-1,y,x+2+rnd()*10,y,"#fff6cfb0",rnd()*1.3)
  }
  function pine(x,y,size,col){
    line(x,y,x,y-size,col,size*.025);
    for(let j=0;j<22;j++){
      const f=.05+j*.041;
      for(const d of [-1,1])line(x,y-size*(1-f),x+d*size*f*(.06+.16*rnd()),y-size*(1-f)+size*.12,col,.35+size*.017)
    }
  }
  function bank(ys,col,trees){
    const pts=hills(ys,[col,col],1);
    for(let i=0;i<330;i++){
      let x=Math.floor(300+rnd()*460);if(pts[x]<218)pine(x,pts[x]+2,3+rnd()*trees,col)
    }
  }
  bank([100,104,123,118,100,133,153,156,219,227,148,129,99],palette[2],11);
  bank([130,130,140,139,117,147,168,188,236,227,175,148,120],palette[3],19);
  bank([150,169,152,163,156,173,198,231,278,235,208,183,151],ink,21);
  for(const [x,y,r] of [[744,174,90],[728,182,60],[756,158,110],[716,189,36],[371,201,54],[399,211,38]])pine(x,y,r,ink);
  c.fillStyle=ink;
  c.fill(new Path2D("M508 216L534 204 558 202 574 186 600 180 617 165 648 161 678 167 696 179 757 165 770 215Z"));
  for(let j=0;j<140;j++){
    const x=604+rnd()*160,y=167+Math.abs(642-x)*.28;
    line(x,y,x-3+rnd()*9,y-rnd()*16,ink,.9)
  }
  for(let j=0;j<41;j++){
    const x=560+rnd()*145,y=189+rnd()*24;
    line(x,y,x+rnd()*15,y-2,"#8886bb57",.8)
  }
  // A seated cat, backlit ears and a curled tail.
  c.translate(631,163);
  c.fillStyle=ink;
  c.fill(new Path2D("M-12 3 Q-18 -4 -11 -18L-9 -29 Q-16 -33 -15 -41L-17 -52L-7 -46Q0 -48 6 -46L14 -53L13 -40 Q15 -31 8 -28 Q9 -21 14 -15Q21 -5 15 3Z"));
  c.lineWidth=5;c.lineCap="round";c.strokeStyle=ink;
  c.stroke(new Path2D("M12 0C27 5 24 20 39 18S56 17 57 23"));
  c.strokeStyle="#ffc29b";c.lineWidth=1.8;c.stroke(new Path2D("M-10 -29Q0 -26 9 -30"));
  c.lineWidth=1;c.stroke(new Path2D("M-16 -51L-15 -39 M-10 -24L-12 -18"));
  c.translate(-631,-163);
  for(let i=0;i<3;i++){
    const x=[482,462,496][i],y=[78,87,69][i];
    c.save();c.translate(x,y);c.scale(1-i*.17,1-i*.17);
    c.strokeStyle=palette[3];c.lineWidth=1.4;c.stroke(new Path2D("M-6 -2Q-2 -2 0 1Q2 -3 6 -4"));c.restore();
  }
  const wash=night?"#25263e":"#eeedff";
  c.fillStyle=blend([wash,wash+"fd",wash+"ed",wash+"83",wash+"00"],165,485,true);c.fillRect(0,0,w,h);
  const pixels=c.getImageData(0,0,canvas.width,canvas.height),p=pixels.data;
  for(let i=0;i<p.length;i+=4){
    const shade=(rnd()-.5)*Math.min(22,((i/4)%canvas.width)/41);
    p[i]+=shade;p[i+1]+=shade;p[i+2]+=shade;
  }
  c.putImageData(pixels,0,0);
}
export function Dusk(){
  const surface=useRef();
  useEffect(()=>{
    const node=surface.current,root=document.documentElement;
    const draw=()=>paint(node,root.dataset.theme==="深色");
    draw();
    const observer=new MutationObserver(draw);
    observer.observe(root,{attributes:true,attributeFilter:["data-theme"]});
    return ()=>observer.disconnect()
  },[]);
  return <canvas aria-hidden="true" className="dusk" ref={surface}/>;
}
