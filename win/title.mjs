// Opens the client in a console window the way the app does. node title.mjs <window title> <client script>
import { spawn } from 'node:child_process';

const [title, script] = process.argv.slice(2);
const psCmd = `Write-Host 'Sentinel Node Manager CLI — type help'; node "${script}"`;
const child = spawn(
  'cmd.exe',
  ['/c', 'start', title === 'OLD' ? '""' : title, 'powershell.exe', '-NoProfile', '-NoLogo', '-NoExit', '-ExecutionPolicy', 'Bypass', '-Command', psCmd],
  { detached: true, stdio: 'ignore', windowsHide: true },
);
child.on('error', (err) => {
  console.error(err.message);
  process.exitCode = 1;
});
child.unref();
