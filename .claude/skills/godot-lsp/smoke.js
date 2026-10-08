// Smoke test: node smoke.js  -> starts bridge.js like Claude Code would, asks for documentSymbol + definition, checks
// that Godot is gone after stdin closes. Exit 0 = pass. (~15 s; spawns one headless Godot editor.)
const { spawn, execSync } = require("child_process");
const path = require("path");
const fs = require("fs");
const root = path.resolve(__dirname, "../../..").split(String.fromCharCode(92)).join("/");
const target = root + "/main/editor_shell.gd";
const text = fs.readFileSync(target, "utf8");
const lines = text.split("\n");
const defLine = lines.findIndex((l) => /^func _ready/.test(l));
const b = spawn("node", [path.join(__dirname, "bridge.js")], { cwd: root, stdio: ["pipe", "pipe", "inherit"] });
let buf = "";
const frame = (o) => { const s = JSON.stringify(o); return "Content-Length: " + Buffer.byteLength(s) + "\r\n\r\n" + s; };
const uri = "file:///" + target;
const fail = (m) => { console.log("FAIL: " + m); b.kill(); process.exit(1); };
b.stdout.on("data", (d) => {
	buf += d;
	if (/"id":1,/.test(buf) && !b.i1) {
		b.i1 = 1;
		b.stdin.write(frame({ jsonrpc: "2.0", method: "initialized", params: {} }));
		b.stdin.write(frame({ jsonrpc: "2.0", method: "textDocument/didOpen", params: { textDocument: { uri, languageId: "gdscript", version: 1, text } } }));
		b.stdin.write(frame({ jsonrpc: "2.0", id: 2, method: "textDocument/documentSymbol", params: { textDocument: { uri } } }));
	}
	if (/"id":2,/.test(buf) && !b.i2) {
		b.i2 = 1;
		if (!/"name":"_ready"/.test(buf)) fail("documentSymbol lacks _ready");
		b.stdin.write(frame({ jsonrpc: "2.0", id: 3, method: "textDocument/definition", params: { textDocument: { uri }, position: { line: defLine, character: 6 } } }));
	}
	if (/"id":3,/.test(buf) && !b.i3) {
		b.i3 = 1;
		console.log("definition reply ok, closing");
		b.stdin.end();
	}
});
b.on("exit", () => {
	setTimeout(() => {
		let left = "";
		try { left = execSync("tasklist", { encoding: "utf8" }); } catch (e) {}
		if (/Godot_v4\.7\.1/.test(left)) fail("Godot still running after bridge exit");
		console.log("PASS");
		process.exit(0);
	}, 1500);
});
b.stdin.write(frame({ jsonrpc: "2.0", id: 1, method: "initialize", params: { processId: null, rootUri: "file:///" + root, capabilities: {} } })); // immediately: tests buffering
setTimeout(() => fail("timeout"), 120000);
