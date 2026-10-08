// PreToolUse(Read) guard: a whole-file Read of a big .gd/.md file puts 10-50k tokens into context and
// that is re-read on every later turn. Deny it and say how to read a range instead. Fails open.
const fs = require("fs");
let raw = "";
process.stdin.on("data", (d) => (raw += d));
process.stdin.on("end", () => {
	try {
		const input = JSON.parse(raw).tool_input || {};
		const p = String(input.file_path || "");
		if (!/\.(gd|md)$/i.test(p) || input.limit) return;
		if (fs.statSync(p).size <= 40000) return;
		const kb = Math.round(fs.statSync(p).size / 1024);
		process.stdout.write(JSON.stringify({
			hookSpecificOutput: {
				hookEventName: "PreToolUse",
				permissionDecision: "deny",
				permissionDecisionReason: `${p} is ${kb} KB. Do not read it whole: grep -n "func name" (or "^#" for a doc), then Read with offset+limit, or ask the \`locate\` agent.`,
			},
		}));
	} catch (e) {
		/* allow */
	}
});
