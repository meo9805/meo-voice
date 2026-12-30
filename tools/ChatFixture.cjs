// Local Chromium editor, no networking, no chat service and no submit action.
const {app, BrowserWindow} = require('electron')
const path = require('node:path')
app.setPath('userData', path.resolve('.build/editor-profile'))
app.commandLine.appendSwitch('force-renderer-accessibility')
let win
app.whenReady().then(async () => {
  win = new BrowserWindow({width:540,height:230,webPreferences:{sandbox:true,contextIsolation:true,nodeIntegration:false}})
  const page = `<!doctype html><meta charset="utf-8"><title>meo · 隔离聊天框</title>
    <style>body{font:16px system-ui;padding:20px}#compose{border:1px solid #999;padding:14px;border-radius:10px}</style>
    <div id="compose" role="textbox" contenteditable="true" aria-multiline="true"><p><br></p></div>
    <script>const field=document.getElementById("compose");field.focus();
    field.onkeydown=e=>{
      if(e.key==='Enter')e.preventDefault()
      if(e.metaKey && e.code==='KeyV'){
        // Reproduce a busy editor that cannot service AX until after the first timeout.
        const until=performance.now()+350
        while(performance.now()<until){}
      }
    }
    let count=0; field.onpaste=()=>count++
    field.oninput=e=>setTimeout(()=>document.title=field.innerText.trim()==='meo听写验证七三九'?'meo-chat-pass-'+count:'meo-chat-other-'+count,30)
    </script>`
  // In-process, offline origin for testing AXWebArea scope. No requests leave Electron.
  require('electron').session.defaultSession.protocol.handle('https',()=>new Response(page,{headers:{'Content-Type':'text/html; charset=utf-8'}}))
  await win.loadURL('https://editor.test/compose?tab=demo')
  app.focus({steal:true})
  win.focus()
  win.webContents.focus()
  win.on('page-title-updated', (_event,title) => {
    if (!title.startsWith('meo-chat-pass-1')) return
    setTimeout(async () => {
      const other = new BrowserWindow({width:450,height:180,webPreferences:{sandbox:true,contextIsolation:true,nodeIntegration:false}})
      await other.loadURL('data:text/html;charset=utf-8,'+encodeURIComponent('<title>meo-chat-other-window</title><textarea autofocus></textarea>'))
      other.focus()
    }, 650)
  })
  setTimeout(()=>app.quit(),35000)
})
