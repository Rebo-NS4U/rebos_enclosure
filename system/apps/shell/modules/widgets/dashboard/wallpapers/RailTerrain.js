// Plot elevation contours from a fixed field so the survey does not shift on workspace changes.
function elevation(x, y) {
    const u=x+.08*Math.sin(y*12+x*3)+.025*Math.sin(y*29-x*8);
    const v=y+.07*Math.sin(x*10-y*2)+.017*Math.cos(x*27+y*6);
    function hill(cx,cy,rx,ry) {
        return Math.exp(-(((u-cx)/rx)**2 + ((v-cy)/ry)**2));
    }
    return hill(.03,.22,.24,.22) + .9*hill(.88,.85,.31,.22)
        + .56*hill(.72,.02,.22,.13) + .28*hill(.22,.94,.2,.13);
}

// Road intersections are shared by adjacent blocks and both bridge approaches.
function drawDistrict(c,w,h,city) {
    const lights=[], scale=Math.min(w,h)/900;
    const columns=[.12,.50,.88];
    for(let u=-.5;u<1.6;) {
        if(columns.every(v=>Math.abs(v-u)>.014)) columns.push(u);
        u+=u>.34 && u<.63 ? .021 : u>.73 ? .056 : .032;
    }
    columns.sort((a,b)=>a-b);
    function node(u,r,side) {
        const suburbs=Math.min(1,Math.abs(u-.5)*3+r*.08);
        const depth=.045+r*.031+r*r*.00055;
        const bend=Math.min(r/4,1)*suburbs;
        return city.bank(u+bend*.021*Math.sin(r*.42+u*15),
            side*(depth+bend*.019*Math.sin(u*23+r*.31)));
    }
    function path(points,close) {
        c.beginPath();
        points.forEach(([x,y],i)=>i?c.lineTo(x,y):c.moveTo(x,y));
        if(close)c.closePath();
    }
    function stroke(points,color,width) {
        path(points,false); c.strokeStyle=color; c.lineWidth=width*scale; c.stroke();
    }
    function road(points,major) {
        stroke(points,major?"#505050":"#343434",major?6:3);
        stroke(points,major?"#202020":"#171717",major?4:1.7);
    }
    c.fillStyle="#090909"; c.fillRect(0,0,w,h);
    for(const side of [-1,1]) {
        for(let r=0;r<28;r++) {
            for(let j=1;j<columns.length;j++) {
                const u=columns[j-1],v=columns[j];
                const a=node(u,r,side),b=node(v,r,side),d=node(u,r+1,side),e=node(v,r+1,side);
                if([a,b,d,e].every(p=>p[0]<-30 || p[0]>w+30 || p[1]<-30 || p[1]>h+30))continue;
                function lot(x,y) {
                    return [0,1].map(k=>(a[k]*(1-x)+b[k]*x)*(1-y)+(d[k]*(1-x)+e[k]*x)*y);
                }
                const dock=u>.68 && side>0, core=u>.33 && v<.65 && r<8;
                const seed=Math.abs(Math.sin(j*57+r*79+side)*8371)%1;
                path([a,b,e,d],true);c.fillStyle="#131313";c.fill();
                const count=dock?1:core?2:3;
                for(let i=0;i<count;i++)for(let k=0;k<(dock?1:2);k++) {
                    const x=(i+.11)/count, y=dock?.19:k*.48+.11;
                    const right=(i+(core?.95:.78+.13*seed))/count;
                    const bottom=dock?.80:y+(core?.34:.21+.09*seed);
                    const roof=[lot(x,y),lot(right,y),lot(right,bottom),lot(x,bottom)];
                    path(roof,true);c.fillStyle=core?"#242424":dock?"#292929":"#1e1e1e";c.fill();
                    stroke(roof.slice(0,2),"#3a3a3a",.8);
                    if(seed>.65)lights.push({x:roof[0][0],y:roof[0][1]});
                    if(dock)for(let n=1;n<5;n++)stroke([lot(x+n*.14,y+.08),lot(x+n*.14,bottom-.08)],"#363636",1);
                }
                if(core)stroke([lot(0,.53),lot(1,.53)],"#292929",1);
            }
        }
        for(let r=0;r<28;r++)road(columns.map(u=>node(u,r,side)),r%5===0);
        columns.forEach((u,j)=>road(Array.from({length:29},(_,r)=>node(u,r,side)),j%7===0 || [.12,.50,.88].includes(u)));
    }
    return lights;
}

function illuminate(c,lights,x,y,radius,strength,ring) {
    c.save();
    c.fillStyle="#e0e0e0";
    for (const light of lights) {
        const distance=Math.hypot(light.x-x,light.y-y);
        const weight=ring ? 1-Math.abs(distance-radius)/30 : 1-distance/radius;
        if (weight<=0) continue;
        c.globalAlpha=strength*weight;
        c.fillRect(light.x-2,light.y-1,4,2);
        c.globalAlpha*=.18;
        c.fillRect(light.x-5,light.y-3,10,6);
    }
    c.restore();
}

function landmarks(c,city,w,h) {
    const scale=Math.min(w,h)/760;
    c.lineWidth=2; c.strokeStyle="#343434";
    for (const side of [-.045,.045]) {
        c.beginPath();
        for(let i=0;i<=100;i++) {
            const p=city.bank(i/100,side);
            if(i) c.lineTo(...p); else c.moveTo(...p);
        }
        c.stroke();
    }
    for(const u of [.12,.50,.88]) {
        const a=city.bank(u,-.045), b=city.bank(u,.045);
        c.beginPath(); c.moveTo(...a); c.lineTo(...b);
        c.strokeStyle="#585858"; c.lineWidth=6*scale; c.stroke();
        c.strokeStyle="#181818"; c.lineWidth=4*scale; c.stroke();
    }
    const places=[[city.central,"CENTRAL EXCHANGE"],[city.west,"WEST BANK"],
        [city.north,"HILL TERRACE"],[city.docks,"EAST DOCKS"],[city.south,"SOUTH YARD"]];
    for(let i=0;i<places.length;i++) {
        const [pos,label]=places[i];
        c.save(); c.translate(...pos); c.scale(scale,scale);
        c.fillStyle="#707070"; c.font="9px monospace"; c.fillText(label,-38,34);
        c.fillStyle="#333333"; c.fillRect(-19,-4,38,8);
        c.fillStyle="#555555"; c.fillRect(-18,-3,36,1);
        for(const x of [-14,12])for(let step=0;step<3;step++)
            c.fillRect(x,5+step*2,4,1);
        c.restore();
    }
}
function activity(c,path,engine,now,index) {
    for(let i=0;i<path.stops.length;i++) {
        const s=path.segments.find(v=>Math.abs(v.start/path.length-path.stops[i])<.000001);
        if(!s) continue;
        const distance=Math.hypot(engine.x-s.x,engine.y-s.y);
        c.fillStyle="#828282";
        if(i===0 || i===2) {
            const count=Math.min(5,Math.floor(distance/12));
            for(let j=0;j<count;j++) c.fillRect(s.x-12+j*4,s.y-5-j%2,1,2);
        } else if(distance<100 && (i!==4 || index===3)) {
            c.globalAlpha=1-distance/100;
            c.fillRect(s.x+6,s.y+8,2,2);
            if(i===4 || i===3) c.fillRect(s.x+16,s.y+9,4,1);
            c.globalAlpha=1;
        }
    }
}
