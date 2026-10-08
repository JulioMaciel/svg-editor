// stdio <-> TCP bridge: Claude Code speaks LSP over stdio, Godot's language server listens on TCP inside a
// (headless) editor. This starts that editor on a free port, relays bytes both ways, and kills it on exit.
// NOTHING but LSP may reach stdout; diagnostics go to build/lsp_bridge.log.
const { spawn, spawnSync } = require("child_process");
const net = require("net");
const fs = require("fs");
const path = require("path");

const GODOT = process.env.GODOT_BIN || "C:/Users/User/Documents/Godot/exe/Godot_v4.7.1-stable_win64.exe";

function findProjectRoot() {
	const starts = [process.env.CLAUDE_PROJECT_DIR, process.cwd(), path.resolve(__dirname, "../../..")];
	for (const s of starts) {
		let d = s;
		while (d && fs.existsSync(d)) {
			if (fs.existsSync(path.join(d, "project.godot"))) return d;
			const up = path.dirname(d);
			if (up === d) break;
			d = up;
		}
	}
	return null;
}

const root = findProjectRoot();
if (!root) {
	process.stderr.write("godot-lsp: project.godot not found\n");
	process.exit(1);
}
const logPath = path.join(root, "build", "lsp_bridge.log");
function log(msg) {
	try {
		fs.mkdirSync(path.dirname(logPath), { recursive: true });
		fs.appendFileSync(logPath, new Date().toISOString() + " " + msg + "\n");
	} catch (e) {}
}

let godot = null;
let quitting = false;
function killGodot() {
	if (godot && godot.pid && !godot.killed) {
		try {
			if (process.platform === "win32") spawnSync("taskkill", ["/PID", String(godot.pid), "/T", "/F"], { stdio: "ignore" });
			else godot.kill("SIGKILL");
		} catch (e) {}
	}
}
function quit(code, why) {
	if (quitting) return;
	quitting = true;
	log("quit " + why);
	killGodot();
	process.exit(code);
}
process.on("exit", killGodot);
process.on("SIGTERM", () => quit(0, "SIGTERM"));
process.on("SIGINT", () => quit(0, "SIGINT"));

// Buffer whatever the client sends until the TCP side is up (it sends `initialize` immediately).
const pending = [];
let sock = null;
process.stdin.on("data", (d) => (sock ? sock.write(d) : pending.push(d)));
process.stdin.on("end", () => quit(0, "stdin end"));

function freePort(cb) {
	const s = net.createServer();
	s.listen(0, "127.0.0.1", () => {
		const p = s.address().port;
		s.close(() => cb(p));
	});
}

function connect(port, tries) {
	const s = net.connect(port, "127.0.0.1");
	s.on("error", () => {
		if (quitting) return;
		if (tries <= 0) return quit(1, "LSP port never opened");
		setTimeout(() => connect(port, tries - 1), 500);
	});
	s.on("connect", () => {
		log("connected port " + port);
		sock = s;
		for (const d of pending) s.write(d);
		pending.length = 0;
		s.on("data", (d) => process.stdout.write(d));
		s.on("close", () => quit(0, "socket closed"));
	});
}

freePort((port) => {
	log("start godot lsp-port=" + port + " root=" + root);
	godot = spawn(GODOT, ["--headless", "--path", root, "--editor", "--lsp-port", String(port)], { stdio: ["ignore", "ignore", "ignore"], windowsHide: true });
	godot.on("exit", (c) => quit(1, "godot exited " + c));
	godot.on("error", (e) => quit(1, "godot spawn error " + e.message));
	connect(port, 160); // ~80 s
});
