"""Finto bridge Hue API v1 per i test (stdlib)."""
import json
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

USER = "testuser"


class FakeBridge:
    def __init__(self):
        self.button = False
        self.log = []                      # (method, path, body)
        self.lights = {
            "1": {"name": "Letto sx", "type": "Extended color light",
                  "state": {"on": True, "bri": 254, "xy": [0.4, 0.4], "ct": 300, "reachable": True, "colormode": "xy"}},
            "2": {"name": "Soffitto", "type": "Dimmable light", "state": {"on": False, "bri": 100, "reachable": True}},
            "3": {"name": "Lampada", "type": "Extended color light", "state": {"on": False, "bri": 50, "reachable": False}},
        }
        self.groups = {
            "81": {"name": "Salotto", "type": "Room", "class": "Living room", "lights": ["3"],
                   "state": {"any_on": False, "all_on": False}, "action": {"on": False, "bri": 50}},
            "83": {"name": "Camera", "type": "Room", "class": "Bedroom", "lights": ["1", "2"],
                   "state": {"any_on": True, "all_on": False}, "action": {"on": True, "bri": 254}},
        }
        self.scenes = {"sc1": {"name": "Relax", "group": "83", "type": "GroupScene", "lights": ["1", "2"]},
                       "sc2": {"name": "Cinema", "group": "81", "type": "GroupScene", "lights": ["3"]}}

    def _refresh(self):
        for g in self.groups.values():
            on = [self.lights[i]["state"]["on"] for i in g["lights"]]
            g["state"] = {"any_on": any(on), "all_on": all(on)}

    def start(self):
        br = self

        class H(BaseHTTPRequestHandler):
            def log_message(self, *a):
                pass

            def _out(self, obj):
                b = json.dumps(obj).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(b)))
                self.end_headers()
                self.wfile.write(b)

            def _body(self):
                n = int(self.headers.get("Content-Length") or 0)
                return json.loads(self.rfile.read(n)) if n else None

            def do_POST(self):
                body = self._body()
                if self.path == "/api":
                    if br.button:
                        return self._out([{"success": {"username": USER}}])
                    return self._out([{"error": {"type": 101, "description": "link button not pressed"}}])
                self._out([{"error": {"type": 4, "description": "method not available"}}])

            def do_GET(self):
                p = self.path.split("/")      # ['', 'api', user, res, ...]
                if len(p) < 4 or p[2] != USER:
                    return self._out([{"error": {"type": 1, "description": "unauthorized user"}}])
                br._refresh()
                res = p[3]
                if res == "lights":
                    return self._out(br.lights)
                if res == "scenes":
                    return self._out(br.scenes)
                if res == "groups":
                    if len(p) == 4:
                        return self._out(br.groups)
                    return self._out(br.groups[p[4]])
                self._out({})

            def do_PUT(self):
                body = self._body()
                br.log.append(("PUT", self.path, body))
                p = self.path.split("/")
                if p[2] != USER:
                    return self._out([{"error": {"type": 1, "description": "unauthorized user"}}])
                if p[3] == "lights":
                    br.lights[p[4]]["state"].update({k: v for k, v in body.items() if k != "transitiontime"})
                elif p[3] == "groups":
                    gid = p[4]
                    targets = list(br.lights) if gid == "0" else br.groups[gid]["lights"]
                    if "on" in body:
                        for i in targets:
                            br.lights[i]["state"]["on"] = body["on"]
                self._out([{"success": {"/x": True}}])

        self.httpd = HTTPServer(("127.0.0.1", 0), H)
        self.port = self.httpd.server_address[1]
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
        return self

    def stop(self):
        self.httpd.shutdown()
