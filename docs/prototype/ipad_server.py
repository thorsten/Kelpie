#!/usr/bin/env python3
"""iPad-Seite des USB-Decks. In a-Shell starten:  python3 ipad_server.py

Liefert die Tastenseite an Safari (http://localhost:8080) und dient als
Briefkasten: Tastendruecke warten hier, bis der Mac sie ueber USB abholt.
Lauscht nur auf 127.0.0.1; mit --all auf allen Schnittstellen.
"""
import json, sys, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from threading import Lock

PORT = 8080
lock = Lock()
queue = []                      # wartende Befehle fuer den Mac
state = {"spaces": [], "mac_seen": 0}

PAGE = """<!doctype html><html lang="de"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
<meta name="apple-mobile-web-app-capable" content="yes">
<title>Spaces</title><style>
:root{color-scheme:dark}
body{margin:0;padding:14px;background:#111;color:#eee;font:16px -apple-system,sans-serif}
#bar{display:flex;justify-content:space-between;margin-bottom:12px;font-size:14px;color:#999}
#bar.off{color:#f66}
#grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(150px,1fr));gap:12px}
button{aspect-ratio:1.25;border:0;border-radius:16px;padding:10px;font:600 16px -apple-system,sans-serif;
 color:#fff;background:#333;display:flex;flex-direction:column;justify-content:space-between;
 text-align:left;word-break:break-word;-webkit-tap-highlight-color:transparent}
button small{font-weight:400;opacity:.8}
button.idle{background:#1f7a3d}button.busy{background:#b36b00}
button.wait{opacity:.5}button:active{transform:scale(.96)}
</style></head><body>
<div id="bar"><span id="conn">verbinde ...</span><span id="count"></span></div>
<div id="grid"></div>
<script>
const LABEL={off:"aus",idle:"bereit",busy:"arbeitet"};
const waiting=new Map();
async function load(){
  let s;
  try{s=await (await fetch("/state",{cache:"no-store"})).json()}catch(e){return}
  const ok=s.age!==null&&s.age<6;
  const bar=document.getElementById("bar");
  bar.className=ok?"":"off";
  document.getElementById("conn").textContent=ok?"Mac verbunden":"Mac nicht verbunden";
  document.getElementById("count").textContent=
    s.spaces.filter(x=>x.state!=="off").length+" von "+s.spaces.length+" aktiv";
  const grid=document.getElementById("grid");grid.textContent="";
  for(const sp of s.spaces){
    if(waiting.has(sp.space)&&waiting.get(sp.space)!==sp.state)waiting.delete(sp.space);
    const b=document.createElement("button");
    b.className=sp.state+(waiting.has(sp.space)?" wait":"");
    const n=document.createElement("span");n.textContent=sp.space;
    const st=document.createElement("small");
    st.textContent=waiting.has(sp.space)?"...":(LABEL[sp.state]||sp.state);
    b.append(n,st);
    b.onclick=async()=>{
      if(sp.state==="busy"&&!confirm(sp.space+" arbeitet noch. Trotzdem beenden?"))return;
      waiting.set(sp.space,sp.state);b.classList.add("wait");
      await fetch("/cmd",{method:"POST",body:JSON.stringify({space:sp.space})});
    };
    grid.append(b);
  }
}
load();setInterval(load,1500);
</script></body></html>"""


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def _send(self, body, ctype="application/json"):
        data = body if isinstance(body, bytes) else json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def _body(self):
        n = int(self.headers.get("Content-Length") or 0)
        return json.loads(self.rfile.read(n) or b"{}")

    def do_GET(self):
        if self.path == "/":
            self._send(PAGE.encode(), "text/html; charset=utf-8")
        elif self.path == "/state":
            with lock:
                seen = state["mac_seen"]
                age = round(time.time() - seen, 1) if seen else None
                self._send({"spaces": state["spaces"], "age": age})
        elif self.path == "/poll":          # vom Mac: Befehle abholen
            with lock:
                cmds, queue[:] = list(queue), []
                state["mac_seen"] = time.time()
            self._send({"commands": cmds})
        else:
            self.send_error(404)

    def do_POST(self):
        try:
            body = self._body()
        except ValueError:
            return self.send_error(400)
        if self.path == "/cmd":             # von der Tastenseite
            space = body.get("space")
            if not isinstance(space, str) or not space:
                return self.send_error(400)
            with lock:
                if space not in queue:
                    queue.append(space)
            self._send({"ok": True})
        elif self.path == "/status":        # vom Mac: aktueller Zustand
            spaces = body.get("spaces")
            if not isinstance(spaces, list):
                return self.send_error(400)
            with lock:
                state["spaces"] = spaces
                state["mac_seen"] = time.time()
            self._send({"ok": True})
        else:
            self.send_error(404)


if __name__ == "__main__":
    host = "" if "--all" in sys.argv else "127.0.0.1"
    print(f"USB-Deck laeuft. In Safari oeffnen: http://localhost:{PORT}")
    ThreadingHTTPServer((host, PORT), Handler).serve_forever()
