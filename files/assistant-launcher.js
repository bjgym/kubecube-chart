// One authenticated connection owns one SDK process. Never accept a command from the caller.
const fs = require('node:fs')
const http = require('node:http')
const net = require('node:net')
const { spawn } = require('node:child_process')
const { createInterface } = require('node:readline')
const { randomUUID } = require('node:crypto')

const dsh = '/opt/agentenv/agent-node/lib/node_modules/@deepseek-ai/dsh'
const cli = dsh + '/lib/bin.js'
const provider = dsh + '/node_modules/@deepseek-ai/dsh-llm-pi-ai/lib/index.js'
for (const file of [cli, provider]) fs.accessSync(file, fs.constants.R_OK)
if (!process.env.ASSISTANT_TOKEN) throw Error('missing assistant token')

net.createServer(socket => {
  let home, child, proxy
  const pending = new Map()
  const close = () => socket.destroy()
  const send = value => socket.write(JSON.stringify(value) + '\n')
  socket.setTimeout(10000, close)
  socket.on('error', close)
  socket.on('close', () => {
    proxy?.close()
    proxy?.closeAllConnections()
    child?.kill('SIGKILL')
    pending.clear()
    if (home && !child) cleanup()
  })
  function cleanup() {
    fs.rm(home, { recursive: true, force: true }, () => {})
  }

  function start({token, model, prompt}) {
    if (token !== process.env.ASSISTANT_TOKEN || !model) return close()
    socket.setTimeout(0)
    home = fs.mkdtempSync('/tmp/assistant-')
    const prefix = '/' + randomUUID()
    // Only the SDK can address this loopback proxy. Relay both endpoints on the same socket.
    proxy = http.createServer((req, res) => {
      const path = req.url.slice(prefix.length)
      if (req.method !== 'POST' || !req.url.startsWith(prefix) || !['/mcp', '/chat/completions'].includes(path)) {
        res.writeHead(405).end()
        return
      }
      const id = randomUUID()
      let body = ''
      req.setEncoding('utf8')
      req.on('data', chunk => { body += chunk; if (body.length > 16 << 20) close() })
      req.on('end', () => {
        pending.set(id, res)
        send({id, path, body})
      })
      res.on('close', () => pending.delete(id))
    })
    proxy.on('error', close)
    proxy.listen(0, '127.0.0.1', () => {
      if (socket.destroyed) return proxy.close()
      try {
        const url = 'http://127.0.0.1:' + proxy.address().port + prefix
        const disabled = 'mcp-resources llm-deepseek tool-fs tool-working-directory persistent-bash persistent-pwsh session-log-deepseek plugin-package-inventory-deepseek'
        const patch = disabled.split(' ').map(id => ({id, disabled:true}))
        const agentenv = {apiKeyEnv:'MODEL_KEY', api:'openai-completions', displayName:'KubeCube', baseURL:url, models:[{id:model, name:model}]}
        patch.push({insert:[
          {id:'llm-pi-ai', name:provider, config:{providers:{agentenv}}},
          {id:'platform', name:'@deepseek-ai/dsh-mcp-client', config:{serverName:'platform', transport:'streamable-http', url:url+'/mcp', failOnStartupError:true}}
        ]})
        fs.writeFileSync(home+'/cordis.patch.yml', JSON.stringify(patch), {mode:0o600})
        child = spawn(process.execPath, [cli, '--profile', 'sdk-minimal'], {
          cwd:home, stdio:['pipe','pipe','ignore'],
          env:{HOME:home, DSH_HOME:home, TMPDIR:home, MODEL_KEY:'platform', DSH_SYSTEM_PROMPT:prompt}
        })
        child.on('error', close).on('close', () => { close(); cleanup() })
        child.stdin.on('error', close)
        createInterface({input:child.stdout}).on('line', line => send({rpc:line}))
        send({cwd:home})
      } catch { close() }
    })
  }

  createInterface({input:socket}).on('line', line => {
    try {
      const msg = JSON.parse(line)
      if (!home) return start(msg)
      if (msg.rpc) return child.stdin.write(JSON.stringify(msg.rpc)+'\n')
      const res = pending.get(msg.id)
      if (!res) return
      res.writeHead(msg.status, {'Content-Type':msg.mime})
      res.end(msg.body)
    } catch { close() }
  })
}).listen(8090, '0.0.0.0')
