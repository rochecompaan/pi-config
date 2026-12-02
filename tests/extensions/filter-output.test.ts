import assert from "node:assert/strict";
import test from "node:test";
import filterOutput from "../../extensions/filter-output.ts";

type ToolResultHandler = (event: any, ctx: any) => Promise<any>;

function createHandler(): ToolResultHandler {
  let handler: ToolResultHandler | undefined;
  const pi = {
    on(name: string, fn: ToolResultHandler) {
      if (name === "tool_result") {
        handler = fn;
      }
    },
  };
  filterOutput(pi as any);
  assert.ok(handler, "expected filter-output to register a tool_result handler");
  return handler;
}

function readEvent(path: string, text: string) {
  return {
    toolName: "read",
    isError: false,
    input: { path },
    content: [{ type: "text", text }],
  };
}

const ctx = { hasUI: false };

test("redacts credential data files", async () => {
  const handle = createHandler();
  const paths = [
    "/home/user/.aws/credentials",
    "/home/user/.claude/.credentials.json",
    "credentials.json",
    "config/service-account-credentials.json",
    "aws_credentials.ini",
    "credentials.yaml",
    "credentials.yml",
    "credentials.toml",
  ];

  for (const path of paths) {
    const res = await handle(readEvent(path, "secret body"), ctx);
    assert.deepEqual(
      res,
      { content: [{ type: "text", text: `[Contents of ${path} redacted for security]` }] },
      `expected ${path} to be redacted`,
    );
  }
});

test("allows source files with credentials in the path", async () => {
  const handle = createHandler();
  const paths = [
    "modules/home/desktop/services/noctalia/ai-usagebar/credentials.py",
    "internal/credentials/config.go",
    "runtime-credentials.js",
    "tests/utils/test_apns2_credentials.py",
    "credentials.ts",
  ];

  for (const path of paths) {
    const res = await handle(readEvent(path, "export const ok = true;"), ctx);
    assert.equal(res, undefined, `expected ${path} not to be redacted`);
  }
});

test("still redacts secret values inside allowed credentials source files", async () => {
  const handle = createHandler();
  const res = await handle(
    readEvent("credentials.py", 'KEY = "sk-1234567890abcdefghij1234"'),
    ctx,
  );
  assert.deepEqual(res, {
    content: [{ type: "text", text: 'KEY = "[OPENAI_KEY_REDACTED]"' }],
  });
});
