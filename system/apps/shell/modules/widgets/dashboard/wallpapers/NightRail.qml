import QtQuick
import "RailGeometry.js" as Rail
import "RailTerrain.js" as Terrain

Rectangle {
    id: rail
    color: "black"
    required property var workspaces
    required property var windows
    required property string output
    required property color accent
    property bool paused: false
    signal workspaceClicked(double desk)
    property var systems: []
    property var routes: []
    property var cars: ({})
    property bool arranging: false
    property var hits: []
    property var hover: null
    property var districtLights: []
    property var echo: null
    property double previous: 0

    function reconcile() {
        if (!width || !height || !workspaces || !windows) return;
        const ordered = workspaces.filter(s => s.output === output &&
            windows.some(w => w.workspace_id === s.id)).sort((a,b) => a.idx-b.idx);
        const now = Date.now();
        for (const line of systems) {
            if (line.width !== width || line.height !== height) {
                line.path = Rail.line(width,height,line.index);
                line.width = width;
                line.height = height;
            }
        }
        const assigned = routes.filter(r=>ordered.some(s=>s.id===r.id));
        const next = ordered.map(s => {
            const old = assigned.find(r=>r.id===s.id);
            let system = old?.system;
            if (!system) {
                const load = line=>assigned.filter(r=>r.system===line).length;
                system = systems.find(line=>!load(line));
                if (!system && systems.length<4) {
                    const index=systems.length;
                    system={index,path:Rail.line(width,height,index),width,height,openedAt:now,opening:0};
                    systems=systems.concat([system]);
                }
                if (!system) system=systems.reduce((a,b)=>load(a)<=load(b)?a:b);
            }
            let berth=old?.berth ?? 0;
            if (!old) while (assigned.some(r=>r.system===system && r.berth===berth)) berth++;
            const home=(system.path.stops[(system.index+berth)%5]+(berth ? .035+Math.floor(berth/5)*.037 : 0))%1;
            const platform=Rail.point(system.path,home);
            const members=windows.filter(w=>w.workspace_id===s.id).sort((a,b)=>a.id-b.id);
            const r={id:s.id,idx:s.idx,active:s.is_active,system,berth,home,platform,members,
                departAt:s.is_active ? (old?.active ? old.departAt : now+3200) : 0,
                phase:old?.phase ?? 0};
            if (!old) assigned.push(r);
            for (const w of members) {
                let car = cars[w.id];
                if (!car) car = cars[w.id] = {desk:s.id, born:now};
                if (car.desk !== s.id && car.pos) {
                    car.from = car.pos;
                    car.legs=Rail.transferLegs(systems,car.index,car.phase,system.index);
                    car.transfer=0;
                }
                car.desk = s.id;
                car.closed = 0;
            }
            return r;
        });
        for (const id in cars) {
            if (!next.some(r => r.members.some(w => w.id === Number(id))) && !cars[id].closed)
                cars[id].closed = now;
        }
        routes = next;
        arranging=systems.some(line=>line.opening<1);
        track.requestPaint();
        traffic.requestPaint();
    }
    function advanceLayout(now) {
        for (const line of systems)
            line.opening=Math.min(1,(now-line.openedAt)/1800);
        arranging=systems.some(line=>line.opening<1);
        track.requestPaint();
    }
    onWorkspacesChanged: Qt.callLater(reconcile)
    onWindowsChanged: Qt.callLater(reconcile)
    onOutputChanged: Qt.callLater(reconcile)
    onWidthChanged: Qt.callLater(reconcile)
    onHeightChanged: Qt.callLater(reconcile)
    onAccentChanged: track.requestPaint()
    Component.onCompleted: reconcile()

    Canvas {
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d");
            c.reset();
            const city=Rail.survey(width,height);
            rail.districtLights = Terrain.drawDistrict(c,width,height,city);
            Terrain.landmarks(c,city,width,height);
        }
    }
    Canvas {
        id: track
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d");
            c.reset();
            for (const line of rail.systems) {
                const p = line.path;
                c.setLineDash([]);
                c.beginPath();
                Rail.trace(c,p,line.opening);
                c.strokeStyle="#292929"; c.lineWidth=8; c.stroke();
                c.strokeStyle="#060606"; c.lineWidth=6; c.stroke();
                c.strokeStyle="#d0d0d0"; c.lineWidth=1.4;
                c.setLineDash([2,4]); c.stroke();
                c.setLineDash([]);
                const live=rail.routes.some(r=>r.system===line);
                for (const phase of p.stops) {
                    if (phase>line.opening) continue;
                    const pt=Rail.point(p,phase);
                    c.fillStyle=live?"#989898":"#383838";
                    c.fillRect(pt.x-4,pt.y-3,8,6);
                }
                const next=(line.index+1)%4;
                const edge=p.stops[[2,3,4,1][line.index]];
                if(line.opening>=edge) {
                    const adjacent=rail.systems[next];
                    const branch=adjacent?.path ?? Rail.line(width,height,next);
                    const start=Rail.point(p,edge);
                    const outgoing=Rail.point(branch,branch.stops[[2,3,4,1][line.index]]+10/branch.length);
                    const thrown=Math.min(1,(adjacent?.opening ?? 0)*12);
                    c.strokeStyle="#999"; c.lineWidth=1.5; c.beginPath();
                    c.moveTo(start.x,start.y);
                    c.lineTo(outgoing.x,outgoing.y+4*(1-thrown));c.stroke();
                    const clear=adjacent && adjacent.opening>=branch.stops[[2,3,4,1][line.index]]+10/branch.length;
                    c.fillStyle=clear?"#aaa":"#86534f"; c.fillRect(outgoing.x+2,outgoing.y-5,3,3);
                }
            }
            for (const r of rail.routes) {
                if (r.system.opening<r.home) continue;
                const p={stop:r.platform.x,y:r.platform.y};
                const ink=r.active ? rail.accent : "#888888";
                const labelSize=Math.min(40,Math.max(12,height*.54/rail.routes.length-30));
                c.font="bold "+labelSize+"px monospace";
                c.fillStyle=ink;
                c.fillText(String(r.idx).padStart(2,"0"),p.stop-44,p.y-22);
                c.fillRect(p.stop-42,p.y-12,84,3);
                for (let dx=-42;dx<40;dx+=5)
                    c.fillRect(p.stop+dx,p.y-8,2,2);
                c.fillStyle="#414141";
                c.fillRect(p.stop+34,p.y-31,1,18);
                c.fillStyle="#141414";
                c.fillRect(p.stop+29,p.y-42,11,16);
                c.fillStyle=ink;
                c.fillRect(p.stop+32,p.y-39,5,5);
                c.fillStyle="#333333";
                c.fillRect(p.stop+32,p.y-32,5,3);
                c.lineWidth=1;
            }
        }
    }
    function sprite(c,pt,id,engine,marked,alpha) {
        c.save();
        c.translate(Math.round(pt.x),Math.round(pt.y)); c.rotate(pt.angle);
        c.globalAlpha = alpha;
        c.scale(1.45,1.45);
        if (engine) {
            const light=c.createLinearGradient(6,0,42,0);
            light.addColorStop(0,"#505050"); light.addColorStop(1,"transparent");
            c.fillStyle=light; c.beginPath(); c.moveTo(6,-1); c.lineTo(42,-6);
            c.lineTo(42,6); c.lineTo(6,1); c.fill();
        }
        c.fillStyle = "#cecece";
        c.fillRect(-7,-3,engine ? 11 : 14,6);
        if (engine) { c.fillRect(4,-1,4,4); c.fillRect(-6,-5,6,2); }
        c.fillStyle = "#161616";
        for (let x=-5; x<4; x+=3) {
            c.fillRect(x,-2,2,2);
            c.fillRect(x+1,1+(id%2),1,1);
        }
        if (marked) { c.fillStyle = accent; c.fillRect(-3,-7,6,2); }
        c.restore();
    }
    function hit(x,y) {
        return hits.find(h => Math.abs(x-h.x)<h.w && Math.abs(y-h.y)<h.h) || null;
    }
    Canvas {
        id: traffic
        anchors.fill: parent
        onPaint: {
            const c = getContext("2d");
            c.reset();
            const now = Date.now(), dt = Math.min(.1,(now-rail.previous)/1000);
            rail.previous = now;
            if (pointer.containsMouse && !rail.hit(pointer.mouseX,pointer.mouseY)) {
                const x=pointer.mouseX, y=pointer.mouseY;
                const glow=c.createRadialGradient(x,y,0,x,y,85);
                glow.addColorStop(0,"rgba(182,192,202,0.09)");
                glow.addColorStop(1,"transparent");
                c.fillStyle=glow;
                c.fillRect(x-85,y-85,170,170);
                Terrain.illuminate(c,rail.districtLights,x,y,115,.9,false);
            }
            if (rail.echo) {
                const t=Math.min(1,(now-rail.echo.start)/950);
                const radius=8+Math.min(width,height)*.34*t;
                c.save();
                c.globalAlpha=.46*(1-t);
                c.strokeStyle="#ddd"; c.lineWidth=1;
                c.setLineDash([3,5]); c.beginPath();
                c.arc(rail.echo.x,rail.echo.y,radius,0,Math.PI*2);
                c.stroke(); c.restore();
                Terrain.illuminate(c,rail.districtLights,rail.echo.x,rail.echo.y,radius,1-t,true);
                if (t===1) rail.echo=null;
            }
            const city=Rail.survey(width,height);
            const a=city.bank(.12,-.045), b=city.bank(.12,.045);
            const crossing=(now%15000)/3800;
            if (crossing<1) {
                c.fillStyle="#858585";
                c.fillRect(a[0]+(b[0]-a[0])*crossing,a[1]+(b[1]-a[1])*crossing,3,1);
            }
            const targets = [];
            for (const r of rail.routes) {
                const p = r.system.path;
                if (r.system.opening<1) {
                    for(const w of r.members) {
                        const car=rail.cars[w.id];
                        if(car.from) rail.sprite(c,car.from,w.id,false,w.is_focused,1);
                    }
                    continue;
                }
                if (r.active && now < r.departAt) {
                    if (r.phase > .5) r.phase -= 1;
                    r.phase *= Math.exp(-7*dt);
                    if (Math.abs(r.phase)<.00015) r.phase=0;
                } else r.phase = (r.phase + dt*22/p.length + 1)%1;
                const engine = Rail.point(p,r.home+r.phase);
                rail.sprite(c,engine,0,true,false,1);
                targets.push({r,x:r.platform.x,y:r.platform.y-10,w:46,h:23},{r,x:engine.x,y:engine.y,w:15,h:10});
                r.members.forEach((w,i) => {
                    const car = rail.cars[w.id];
                    const age = Math.min(1,(now-car.born)/460);
                    const spacing = Math.min(25,p.length/(r.members.length+2));
                    const phase=((r.home+r.phase-((i+1)*spacing+24*(1-age)*(1-age))/p.length)%1+1)%1;
                    let pt=Rail.point(p,phase);
                    car.index=r.system.index;
                    car.phase=phase;
                    if(car.from) {
                        if(!car.transfer) car.transfer=now;
                        const t=Math.min(1,(now-car.transfer)/2800);
                        const sample=Rail.transferPoint(rail.systems,car.legs,phase,t);
                        pt=sample.pt; car.index=sample.index; car.phase=sample.phase;
                        if(t===1)car.from=null;
                    }
                    car.pos = pt;
                    rail.sprite(c,pt,w.id,false,w.is_focused,age);
                    targets.push({r,x:pt.x,y:pt.y,w:13,h:10});
                });
                Terrain.activity(c,p,engine,now,r.system.index);
            }
            for (const id in rail.cars) {
                const car=rail.cars[id];
                if (!car.closed) continue;
                const t=(now-car.closed)/400;
                if (t>=1 || !car.pos) { delete rail.cars[id]; continue; }
                const pt=car.pos;
                rail.sprite(c,{x:pt.x-18*t*Math.cos(pt.angle),y:pt.y-18*t*Math.sin(pt.angle),angle:pt.angle},Number(id),false,false,1-t);
            }
            rail.hits=targets;
            rail.hover=pointer.containsMouse ? rail.hit(pointer.mouseX,pointer.mouseY) : null;
        }
    }
    Timer {
        interval: rail.arranging ? 16 : 40
        repeat: true
        running: rail.visible && !rail.paused
        onTriggered: {
            if (rail.arranging) rail.advanceLayout(Date.now());
            traffic.requestPaint();
        }
    }
    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: rail.hover ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: mouse => {
            const h=rail.hit(mouse.x,mouse.y);
            if (h) rail.workspaceClicked(h.r.id);
            else rail.echo={x:mouse.x,y:mouse.y,start:Date.now()};
        }
    }
    Text {
        visible: !!rail.hover
        x: Math.max(4,Math.min(parent.width-width-4,pointer.mouseX+14))
        y: Math.max(4,pointer.mouseY-height-12)
        color: "#ddd"; font.family: "monospace"; font.pixelSize: 11
        text: rail.hover ? "Workspace "+rail.hover.r.idx+" · "+rail.hover.r.members.length+
            (rail.hover.r.members.length===1 ? " window" : " windows") : ""
    }
}
