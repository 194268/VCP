module.exports = {
  apps: [{
    name: "my-electron-app",
    script: "D:/VCP/VCPChat/node_modules/electron/dist/electron.exe",
    args: ["."],
    cwd: "D:/VCP/VCPChat",
    interpreter: "none",
    watch: false,
    autorestart: false,
    error_file: "D:/VCP/VCPChat/logs/pm2-error.log",
    out_file: "D:/VCP/VCPChat/logs/pm2-out.log",
    merge_logs: true,
    env: {
      ELECTRON_ENABLE_LOGGING: "1"
    }
  }]
}