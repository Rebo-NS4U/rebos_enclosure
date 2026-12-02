// All surveys use the same interchange, neighborhoods, docks and freight yard.
function survey(w,h) {
    const bank = (u,offset) => {
        const x=(u-.5)*w, y=h*(.14*Math.sin(x/h*4.3)+.05*Math.sin(x/h*8.1))+offset*h;
        return [.5*w+x*Math.cos(.34)+y*Math.sin(.34),.49*h-x*Math.sin(.34)+y*Math.cos(.34)];
    };
    return {central:bank(.5,-.045), west:bank(.12,-.045), docks:bank(.88,.045),
        north:[w*.40,h*.15], south:[w*.63,h*.84], bank};
}
function line(w,h,index) {
    const city=survey(w,h), {central,west,docks,north,south,bank}=city;
    const at=(x,y)=>[w*x,h*y];
    const shore=(a,b,side)=>Array.from({length:13},(_,i)=>bank(a+(b-a)*i/12,side));
    const paths=[
        [central,...shore(.48,.12,-.045),at(.18,.34),north,at(.58,.19),...shore(.78,.88,-.045),docks,...shore(.85,.60,.045),south,at(.49,.78),bank(.5,.045),central],
        [central,north,at(.31,.19),west,at(.26,.67),south,at(.68,.77),docks,at(.74,.41),central],
        [central,at(.30,.32),north,at(.65,.12),at(.88,.22),docks,at(.86,.68),south,at(.27,.86),west,at(.19,.48),central],
        [central,bank(.5,.045),at(.55,.76),south,at(.78,.84),at(.78,.58),docks,at(.82,.28),at(.47,.28),north,at(.32,.15),at(.32,.45),west,bank(.28,-.09),central]
    ];
    const loop=paths[index].slice(0,-1);
    const origin=[central,north,docks,south][index];
    const first=loop.findIndex(v=>v[0]===origin[0] && v[1]===origin[1]);
    const vertices=loop.slice(first).concat(loop.slice(0,first),[origin]), segments=[];
    let length=0;
    for(let i=1;i<vertices.length;i++) {
        const [x,y]=vertices[i-1], dx=vertices[i][0]-x,dy=vertices[i][1]-y,size=Math.hypot(dx,dy);
        if(size) segments.push({x,y,dx:dx/size,dy:dy/size,size,start:length});
        length+=size;
    }
    const stops=[central,west,north,docks,south].map(([x,y])=>{
        const segment=segments.reduce((a,b)=>Math.hypot(b.x-x,b.y-y)<Math.hypot(a.x-x,a.y-y)?b:a);
        return segment.start/length;
    });
    return {segments,length,stops};
}
function point(path,phase) {
    const d=((phase%1+1)%1)*path.length;
    const s=path.segments.find(seg=>d<seg.start+seg.size)||path.segments[0];
    return {x:s.x+s.dx*(d-s.start),y:s.y+s.dy*(d-s.start),angle:Math.atan2(s.dy,s.dx)};
}
function trace(c,path,progress) {
    c.moveTo(path.segments[0].x,path.segments[0].y);
    for(const s of path.segments) {
        const d=Math.min(s.size,progress*path.length-s.start);
        if(d<=0) break;
        c.lineTo(s.x+d*s.dx,s.y+d*s.dy);
    }
}

// In clockwise service order the district edges meet at Hill Terrace,
// East Docks, South Yard and West Bank.
function transferLegs(lines,source,phase,target) {
    const queue=[[source]],seen=[source];
    while(queue.length) {
        const chain=queue.shift(), current=chain[chain.length-1];
        if(current===target) {
            const legs=[];
            for(let i=1;i<chain.length;i++) {
                const a=chain[i-1],b=chain[i];
                const edge=(a+1)%4===b?a:b;
                const station=[2,3,4,1][edge];
                const end=lines[a].path.stops[station];
                legs.push({index:a,start:phase,end});
                phase=lines[b].path.stops[station];
            }
            legs.push({index:target,start:phase});
            return legs;
        }
        for(const n of [(current+1)%4,(current+3)%4])
            if(lines[n] && !seen.includes(n)){seen.push(n);queue.push(chain.concat(n));}
    }
    return [];
}
function transferPoint(lines,legs,end,t) {
    let total=0;
    const spans=legs.map(leg=>{
        const delta=(( (leg.end ?? end)-leg.start+1.5)%1)-.5;
        const length=Math.abs(delta)*lines[leg.index].path.length;
        total+=length;
        return {delta,length};
    });
    let remaining=t*total;
    for(let i=0;i<legs.length;i++) {
        const leg=legs[i],span=spans[i];
        if(remaining<=span.length || i===legs.length-1) {
            const phase=leg.start+span.delta*Math.min(1,remaining/Math.max(.000001,span.length));
            return {index:leg.index,phase,pt:point(lines[leg.index].path,phase)};
        }
        remaining-=span.length;
    }
}
