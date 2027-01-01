"""A made-up crew portal and sign-in page for the tests, with the same steps as the real ones. Every name and flight is invented.
Usage: portal.py [YYYY-MM-DD]   The day is "today" in the made-up roster."""
import json, os, subprocess, sys, threading, uuid
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

PORTAL, LOGIN = "http://localhost:8765", "http://localhost:8766"
GOOD = "good \"word' of\\pass&=+"
state = {"version": "first", "mode": "ok", "tries": 0, "looks": 0, "reports": 0}
sessions = set()
today = datetime.fromisoformat(sys.argv[1] if len(sys.argv) > 1 else "2026-12-14").replace(tzinfo=timezone.utc)

ME = {"crewId": "4242", "givenNames": "SAMI", "surname": "TESTEUR", "position": "OPL", "base": "CMN"}
CREW = [("7001", "YOUSSEF", "ALAMI", "CDB"), ("7002", "NADIA", "BENNIS", "CC"), ("7003", "KARIM", "TAZI", "CA"), ("7004", "LINA", "FASSI", "CA")]
OTHER = [("7005", "OMAR", "IDRISSI", "CDB"), ("7006", "SARA", "KETTANI", "CC"), ("7003", "KARIM", "TAZI", "CA"), ("7007", "AMINE", "RAMI", "CA")]
WAITING = [("7005", "OMAR", "IDRISSI", "CDB"), ("7008", "HICHAM", "SEFRIOUI", "OPL"), ("7006", "SARA", "KETTANI", "CC")]
TAGS = [{"id": "I", "descr": "Instructor", "crewIds": ["7001"]}, {"id": "S", "descr": "Trainee cabin", "crewIds": ["7004"]}, {"id": "REQUEST_CBR", "descr": "Requested by crew in CBR", "crewIds": ["7003"]}]
EXAMINER = ("7009", "REDA", "LAHLOU", "EF")
crew = lambda people: [{"crewId": i, "givenNames": g, "surname": s, "position": p, "base": "CMN"} for i, g, s, p in people] + [ME]

def at(day, clock):
    hours, minutes = map(int, clock.split(":"))
    return today + timedelta(days=day, hours=hours, minutes=minutes)

def part(kind, start, minutes, a="CMN", b="CMN", **more):
    iso = lambda t: t.strftime("%Y-%m-%dT%H:%M:%SZ")
    return {"type": kind, "startStation": a, "endStation": b, "startTime": iso(start), "endTime": iso(start + timedelta(minutes=minutes)),
            "duration": minutes, "durationMinutes": minutes, "isWholeDayActivity": False, **more}

def leg(day, clock, number, a, b, minutes, plane="738", tail="CNROA", people=CREW, **more):
    start = at(day, clock)
    return part("flight-leg", start, minutes, a, b, carrier="AT", flightNumber=number, aircraftType=plane, tail=tail, blockTimeMinutes=minutes, isCancelled=False,
                scheduledStartTime=start.strftime("%Y-%m-%dT%H:%M:%SZ"), dor=(today + timedelta(days=day)).strftime("%d%b%Y").upper(), role={"id": "OPL", "isPassive": False}, assignedCrew=crew(people), **more)

report = lambda day, clock, where="CMN": part("briefing", at(day, clock), 60, where, where)
trip = lambda *parts: {"type": "trip", "fleetType": "B737", "key": {"name": f"F{next((p['flightNumber'] for p in parts if 'flightNumber' in p), 0)}_{parts[0]['startTime'][:10].replace('-', '')}_51000", "role": "OPL"}, "startTime": parts[0]["startTime"], "endTime": parts[-1]["endTime"], "activities": list(parts)}
stay = lambda day, clock, minutes, where, hotel: part("layover", at(day, clock), minutes, where, where, hotel={"name": hotel, "country": "FR"})
ground = lambda day, clock, minutes, code, group, words, **more: trip(part("ground-task", at(day, clock), minutes, activityCode={"id": code, "group": group, "description": words}, **more))
whole = lambda day, code, words: {**part("personal-activity", at(day, "00:00"), 1440, activityCode={"id": code, "description": words}), "isWholeDayActivity": True}

def soon():
    """One flight with its report time 72 minutes from now, by the real clock."""
    start = datetime.now(timezone.utc).replace(second=0, microsecond=0) + timedelta(minutes=72)
    fly = leg(0, "00:00", 760, "CMN", "CDG", 185)
    fly.update({k: v for k, v in part("", start + timedelta(minutes=60), 185).items() if k in ("startTime", "endTime")})
    return {"entity": {"crewId": 4242, "activities": [trip(part("briefing", start, 60), fly)]}}

def roster():
    if state["version"] == "soon": return soon()
    if state["version"] == "short": return {"entity": {"crewId": 4242, "activities": [whole(1, "CM", "REPOS MEDICAL")]}}
    late = state["version"] in ("changed", "january")
    list_ = [
        trip(report(-13, "07:00"), leg(-13, "08:00", 762, "CMN", "CDG", 185), stay(-13, "11:35", 1165, "CDG", "CREW HOTEL PARIS"), report(-12, "07:00", "CDG"), leg(-12, "08:00", 763, "CDG", "CMN", 190)),
        trip(report(-8, "08:00"), leg(-8, "09:00", 834, "CMN", "BRU", 205, people=OTHER), leg(-8, "13:20", 835, "BRU", "CMN", 210, people=OTHER)),
        ground(-6, "06:00", 480, "RV3", "SBH", "RESERVE 3", isStandby=True),
        trip(report(-4, "15:00"), leg(-4, "16:00", 560, "CMN", "ALG", 125, "7M8", "CNMAX"), stay(-4, "18:35", 800, "ALG", "CREW HOTEL ALGIERS"), leg(-3, "09:00", 561, "ALG", "CMN", 130, "7M8", "CNMAX")),
        whole(0, "OFF", "JOUR OFF"),
        trip(report(1, "07:00"), leg(1, "08:00", 760, "CMN", "CDG", 185, trainingTags=TAGS), stay(1, "11:35", 1165, "CDG", "Hotel Test CR7 - COCKPIT CREW BOOKING"), report(2, "07:00", "CDG"), leg(2, "08:00", 761, "CDG", "CMN", 190, "7M8", "CNMAX", trainingTags=TAGS)),
        ground(5, "06:00", 480, "RV3", "SBH", "RESERVE 3", isStandby=True, assignedCrew=crew(WAITING)),
        trip(report(6, "08:40" if late else "08:00"), leg(6, "09:40" if late else "09:00", 832, "CMN", "BRU", 205, people=OTHER), leg(6, "14:00" if late else "13:20", 833, "BRU", "CMN", 210, people=OTHER)),
        trip(report(8, "13:00"), leg(8, "14:00", 982, "CMN", "LIS", 96), stay(8, "16:06", 1014, "LIS", "CREW HOTEL LISBON"), report(9, "09:00", "LIS"), leg(9, "10:00", 983, "LIS", "CMN", 90)),
        ground(10, "08:00", 240, "FB", "SIM", "FULL FLIGHT", isTraining=True, assignedCrew=crew([EXAMINER, CREW[0]])),
        trip(report(12, "21:30"), leg(12, "22:30", 501, "CMN", "DSS", 215), stay(13, "02:15", 1300, "DSS", "CREW HOTEL DAKAR"), leg(14, "01:10", 502, "DSS", "CMN", 210)),
        *[whole(day, "CA", "CONGE ANNUEL") for day in (15, 16, 17)],
        # The first of January is day 18.
        *[trip(report(day, "07:00"), leg(day, "08:00", 760, "CMN", "CDG", 185), leg(day, "12:00", 761, "CDG", "CMN", 190)) for day in (19, 22, 25, 29, 33, 40) if state["version"] == "january"],
    ]
    return {"entity": {"crewId": 4242, "activities": list_}}

# The flights around the reserve of day 5, from 06:00 to 14:00: number, day, time, destination, minutes, aircraft, people.
TRAINEE, TEACHER = ("7010", "ADAM", "BERRADA", "OPL"), ("7011", "SALMA", "CHRAIBI", "CDB TRI")
TIMETABLE = [(700, 5, "05:30", "ORY", 170, "738", CREW), (780, 5, "07:30", "CDG", 185, "738", [TEACHER, TRAINEE, *CREW[1:]]), (200, 5, "08:00", "JFK", 480, "788", CREW), (970, 5, "08:15", "MAD", 110, "7M8", [OTHER[0], WAITING[1], ("7012", "KARIM", "DAHBI", "OPL"), *OTHER[1:]]),
             (950, 5, "10:00", "MXP", 180, "E90", CREW), (401, 5, "12:50", "RAK", 50, "738", CREW), (930, 5, "15:45", "GVA", 180, "7M4", []), (834, 5, "15:46", "BRU", 200, "738", CREW)]
reports = {}
FORMS = {"reportTemplates": [
    {"displayName": "Crew on flight", "templateId": "report_sources.crew_on_flight_crewaccess", "mimeType": "text/html", "parameters": [{"displayName": "Flight Number", "name": "flight", "type": "integer", "required": True}, {"displayName": "Date (UTC)", "name": "date", "type": "date", "required": True}]},
    {"displayName": "Timetable", "templateId": "report_sources.flightlist_leg_crewaccess", "mimeType": "text/html", "parameters": [{"displayName": n, "name": k, "type": t} for n, k, t in (("From date (UTC)", "from_date", "date"), ("To date (UTC)", "to_date", "date"), ("Departure Station", "dep", ""), ("Arrival Station", "arr", ""))]}]}

def write_report(form):
    """The same tables as the real reports, or nothing if the form is not filled the way the real page does."""
    values = {p["name"]: p["value"] for p in form["parameters"] if p["type"]["type"] in ("date", "integer", "")}
    row = lambda *cells: "<tr>" + "".join(f"<td><span>{c or '&nbsp;'}</span></td>\n" for c in cells) + "</tr>"
    stamp = lambda t: t.strftime("%d%b%Y %H:%M")
    if form["templateId"] == "report_sources.flightlist_leg_crewaccess":
        days = [datetime.strptime(values[k], "%Y%m%d").replace(tzinfo=timezone.utc) for k in ("from_date", "to_date")]
        lines = [row(n, "", stamp(at(d, t)), "CMN", to, stamp(at(d, t) + timedelta(minutes=m)), "AT", plane) for n, d, t, to, m, plane, _ in TIMETABLE if days[0] <= at(d, t) < days[1] + timedelta(days=1) and values["dep"] == "CMN" and values["arr"] == ""]
        return page("<h1>Timetable</h1><table><tr>" + "".join(f"<th>{h}</th>" for h in ("Flight", "Suffix", "STD (UTC)", "Dep", "Arr", "STA (UTC)", "Carrier", "A/C")) + "</tr>" + "".join(lines) + "</table>")
    people = next(p for n, d, *_, p in TIMETABLE if str(n) == values["flight"] and at(d, "00:00").strftime("%Y%m%d") == values["date"])
    lines = [row(f"{i:02}", p, f"{s} {g}, {id_}") + row("", "AT1/19DEC2026") for i, (id_, g, s, p) in enumerate(people, 1)]
    return page(f"<table><tr><td>Crew On Flight</td></tr></table><p>Crew on AT{values['flight']}</p><table>{row('Operating')}{''.join(lines)}{row('Positioning')}{row('01', 'CDB', 'SEFRIOUI RACHID, 7099')}</table>")

page = lambda form, extra="": f"<html><body {extra}>{form}</body></html>"
relay = lambda url, name: page(f'<FORM METHOD="POST" ACTION="{url}"><INPUT TYPE="HIDDEN" NAME="{name}" VALUE="a+b/&#61;"><INPUT TYPE="HIDDEN" NAME="RelayState" VALUE="r"></FORM>', 'onload="document.forms[0].submit()"')
sign_in = lambda error="": page(f'<form method="post" id="loginForm" action="/adfs/ls/?id=1"><span id="errorText">{error}</span><input id="u" name="UserName" type="email"><input name="Password" type="password"><input type="hidden" name="AuthMethod" value="FormsAuthentication"><input type="submit" value="Sign in" style="font-size:30px"></form>')

class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_): pass
    def body(self): return {k: v[0] for k, v in parse_qs(self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode(), keep_blank_values=True).items()}
    def answer(self, text, kind="text/html", status=200, **headers):
        self.send_response(status)
        for name, value in {"Content-Type": kind, "Content-Length": len(text.encode()), **headers}.items(): self.send_header(name.replace("_", "-"), str(value))
        self.end_headers()
        self.wfile.write(text.encode())

class Portal(Handler):
    def do_GET(self):
        path = urlparse(self.path)
        if path.path == "/control":
            state.update({k: v[0] for k, v in parse_qs(path.query).items()})
            if state.get("theme") in ("light", "dark"): subprocess.run(["xcrun", "simctl", "ui", os.environ["SIM"], "appearance", state.pop("theme")], timeout=20)
            # The face of the simulated iPhone: known to it, or just recognised.
            face = state.pop("face", None)
            tell = lambda *words: subprocess.run(["xcrun", "simctl", "spawn", os.environ["SIM"], "notifyutil", *words], timeout=20)
            if face == "enroll": tell("-s", "com.apple.BiometricKit.enrollmentChanged", "1"); tell("-p", "com.apple.BiometricKit.enrollmentChanged")
            if face == "match": tell("-p", "com.apple.BiometricKit_Sim.pearl.match")
            if path.query == "reset": state.update(version="first", mode="ok", tries=0, looks=0, reports=0); sessions.clear()
            return self.answer(json.dumps(state), "application/json")
        if path.path == "/home": return self.answer("<h1>Portal</h1>")
        if path.path.startswith("/access/rs/report"):
            if not self.signed_in(): return self.answer(relay(LOGIN + "/adfs/ls/", "SAMLRequest"))
            if path.path.endswith("/reporttemplates"): return self.answer(json.dumps(FORMS), "application/json")
            return self.answer(reports[path.path.split("/")[-1]])
        state["looks"] += 1
        if state["mode"] == "down": return self.answer("maintenance", status=503)
        if not self.signed_in(): return self.answer(relay(LOGIN + "/adfs/ls/", "SAMLRequest"))
        self.answer(json.dumps({"entity": {"crewId": 4242, "activities": []}} if state["mode"] == "empty" else roster()), "application/json")
    def cookies(self): return dict(c.strip().split("=", 1) for c in (self.headers.get("Cookie") or "").split(";") if "=" in c)
    def signed_in(self): return self.cookies().get("S") in sessions
    def do_POST(self):
        if self.path == "/access/rs/reportmanager/v1/generatereports":
            form, id_ = json.loads(self.rfile.read(int(self.headers["Content-Length"]))), uuid.uuid4().hex
            if not self.signed_in(): return self.answer(relay(LOGIN + "/adfs/ls/", "SAMLRequest"))
            # The real portal does the same: a form must bring back the code given out at sign-in.
            if self.headers.get("X-XSRF-TOKEN") != self.cookies().get("XSRF-TOKEN"): return self.answer("Forbidden CSRF", status=403)
            state["reports"] += 1
            reports[id_] = write_report(form)
            return self.answer(json.dumps({"uri": f"{PORTAL}/access/rs/reports/{id_}", "mimeType": "text/html"}), "application/json")
        fields, id_ = self.body(), uuid.uuid4().hex
        if fields.get("SAMLResponse") != "a+b/=": return self.answer("bad relay", status=400)
        sessions.add(id_)
        self.answer("", status=302, Location="/home", Set_Cookie=f"S={id_}; path=/; httponly", Set_cookie=f"XSRF-TOKEN={uuid.uuid4().hex}; path=/")

class Login(Handler):
    def do_POST(self):
        fields = self.body()
        if "code" in fields: return self.answer(relay(PORTAL + "/saml", "SAMLResponse") if fields["code"] == "123" else "no")
        if "UserName" not in fields: return self.answer(sign_in())
        state["tries"] += 1
        if fields.get("AuthMethod") != "FormsAuthentication" or fields["Password"] != GOOD: return self.answer(sign_in("Incorrect user ID or password."))
        if state["mode"] == "code": return self.answer(page('<h1>Code</h1><form method="post" action="/adfs/ls/"><input name="code" aria-label="Code" style="font-size:40px"><button style="font-size:40px">OK</button></form>'))
        self.answer(relay(PORTAL + "/saml", "SAMLResponse"))

if __name__ == "__main__":
    threading.Thread(target=ThreadingHTTPServer(("127.0.0.1", 8766), Login).serve_forever, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", 8765), Portal).serve_forever()
