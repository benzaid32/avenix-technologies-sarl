import { spawn } from "node:child_process";
import { createServer } from "node:net";
import { fileURLToPath } from "node:url";

const appDirectory = fileURLToPath(new URL("..", import.meta.url));
const nextCli = fileURLToPath(new URL("../node_modules/next/dist/bin/next", import.meta.url));
const playwrightCli = fileURLToPath(
  new URL("../node_modules/@playwright/test/cli.js", import.meta.url),
);

function reservePort() {
  return new Promise((resolve, reject) => {
    const probe = createServer();
    probe.unref();
    probe.once("error", reject);
    probe.listen(0, "127.0.0.1", () => {
      const address = probe.address();
      if (!address || typeof address === "string") {
        probe.close(() => reject(new Error("Unable to reserve a browser-test port.")));
        return;
      }
      probe.close((error) => (error ? reject(error) : resolve(address.port)));
    });
  });
}

function waitForServer(url, server, timeoutMilliseconds = 120_000) {
  const deadline = Date.now() + timeoutMilliseconds;

  return new Promise((resolve, reject) => {
    const attempt = async () => {
      if (server.exitCode !== null) {
        reject(new Error(`Production server exited before readiness (${server.exitCode}).`));
        return;
      }

      try {
        const response = await fetch(`${url}/login`, { redirect: "manual" });
        if (response.status >= 200 && response.status < 500) {
          resolve();
          return;
        }
      } catch {
        // The socket is not ready yet.
      }

      if (Date.now() >= deadline) {
        reject(new Error("Timed out waiting for the production browser-test server."));
        return;
      }

      setTimeout(attempt, 200);
    };

    void attempt();
  });
}

function runPlaywright(baseURL) {
  return new Promise((resolve, reject) => {
    const runner = spawn(process.execPath, [playwrightCli, "test"], {
      cwd: appDirectory,
      env: { ...process.env, PLAYWRIGHT_BASE_URL: baseURL },
      stdio: "inherit",
      windowsHide: true,
    });

    runner.once("error", reject);
    runner.once("exit", (code, signal) => {
      if (signal) {
        reject(new Error(`Playwright terminated by ${signal}.`));
        return;
      }
      resolve(code ?? 1);
    });
  });
}

const port = await reservePort();
const baseURL = `http://localhost:${port}`;
let serverOutput = "";
const server = spawn(
  process.execPath,
  [nextCli, "start", "--hostname", "localhost", "--port", String(port)],
  {
    cwd: appDirectory,
    env: { ...process.env, AVENIX_SITE_URL: baseURL },
    stdio: ["ignore", "pipe", "pipe"],
    windowsHide: true,
  },
);

for (const stream of [server.stdout, server.stderr]) {
  stream.setEncoding("utf8");
  stream.on("data", (chunk) => {
    serverOutput = `${serverOutput}${chunk}`.slice(-16_384);
  });
}

try {
  await waitForServer(baseURL, server);
  process.exitCode = await runPlaywright(baseURL);
} catch (error) {
  process.exitCode = 1;
  process.stderr.write(`${error instanceof Error ? error.message : String(error)}\n`);
  if (serverOutput) process.stderr.write(serverOutput);
} finally {
  if (server.exitCode === null) server.kill();
}
