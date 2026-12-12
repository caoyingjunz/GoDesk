/* GoDesk Web 控制端：浏览器原生 WebRTC 对接 GoDesk 信令。 */
(function () {
  'use strict';

  const SIGNAL_URL = window.GODESK_SIGNAL_URL || 'ws://127.0.0.1:9000/signal';
  const $ = (id) => document.getElementById(id);
  const els = {
    dot: $('statusDot'), target: $('target'), connect: $('connectBtn'), disconnect: $('disconnectBtn'),
    stage: $('stage'), screen: $('screen'), placeholder: $('placeholder'),
    sState: $('sState'), sTarget: $('sTarget'), sCodec: $('sCodec'), sSize: $('sSize'),
    sFrames: $('sFrames'), sFps: $('sFps'), log: $('log'),
  };

  let ws = null, pc = null, dc = null, myId = null, targetId = null, authToken = null;
  let iceServers = [{ urls: 'stun:stun.l.google.com:19302' }];
  let frameCount = 0, fpsTimer = null, lastFrameAt = 0;
  const pendingCandidates = [];

  function log(msg) {
    const d = document.createElement('div');
    const t = new Date().toLocaleTimeString('zh-CN', { hour12: false });
    d.textContent = `[${t}] ${msg}`;
    els.log.appendChild(d);
    while (els.log.childNodes.length > 80) els.log.removeChild(els.log.firstChild);
    els.log.scrollTop = els.log.scrollHeight;
  }

  function setState(state, dotClass) {
    els.sState.textContent = state;
    els.dot.className = 'dot' + (dotClass ? ' ' + dotClass : '');
  }

  function genId() { return window.GODESK_CTRL_ID || ('ctrl-' + Math.floor(Math.random() * 100000)); }

  function send(msg) {
    if (ws && ws.readyState === WebSocket.OPEN) ws.send(JSON.stringify(msg));
  }

  function connect() {
    targetId = els.target.value.trim();
    if (!targetId) { alert('请输入目标设备 ID'); return; }
    authToken = $('token').value.trim();
    myId = genId();
    frameCount = 0;
    log(`连接信令 ${SIGNAL_URL}`);
    setState('连接信令中', 'wait');
    els.connect.disabled = true;
    els.disconnect.disabled = false;

    ws = new WebSocket(SIGNAL_URL);
    ws.onopen = () => {
      log('信令已连接，注册控制端 ' + myId);
      // 控制端注册：Hello 携带目标房间（与被控端同房间）
      send({ type: 'hello', id: myId, role: 'controller', room: targetId, token: authToken || undefined });
      setState('等待被控端', 'wait');
    };
    ws.onmessage = (ev) => onSignal(JSON.parse(ev.data));
    ws.onerror = () => { log('信令连接错误'); };
    ws.onclose = () => {
      log('信令已断开');
      if (els.connect.disabled) resetUI();
    };
  }

  async function onSignal(msg) {
    switch (msg.type) {
      case 'hello_ack':
        log(msg.ok ? `注册成功，房间 ${msg.room}` : `注册失败：${msg.reason}`);
        if (msg.iceServers && msg.iceServers.length) {
          iceServers = msg.iceServers;
          log(`收到 ${msg.iceServers.length} 个 ICE 服务器配置（含 TURN 中继）`);
        }
        break;
      case 'peer_online':
        log(`被控端 ${msg.peer} 在线，发起 WebRTC 协商`);
        if (msg.role === 'agent') await createOffer();
        break;
      case 'peer_offline':
        log(`被控端 ${msg.peer} 离线`);
        setState('对端离线', '');
        break;
      case 'answer':
        log('收到 answer，设置远端描述');
        await pc.setRemoteDescription({ type: 'answer', sdp: msg.sdp });
        await flushCandidates();
        break;
      case 'candidate':
        const c = { candidate: msg.candidate, sdpMid: msg.sdpMid, sdpMLineIndex: msg.sdpMLineIndex, usernameFragment: msg.usernameFragment };
        if (pc && pc.remoteDescription && pc.remoteDescription.type) {
          try { await pc.addIceCandidate(c); } catch (e) { log('添加候选失败: ' + e.message); }
        } else {
          pendingCandidates.push(c);
        }
        break;
      case 'error':
        log('信令错误：' + (msg.message || msg.code));
        break;
      case 'bye':
        log('被控端结束会话');
        resetUI();
        break;
    }
  }

  async function createOffer() {
    pc = new RTCPeerConnection({ iceServers: iceServers });
    pc.onicecandidate = (ev) => {
      if (ev.candidate) {
        send({ type: 'candidate', candidate: ev.candidate.candidate, sdpMid: ev.candidate.sdpMid,
               sdpMLineIndex: ev.candidate.sdpMLineIndex, usernameFragment: ev.candidate.usernameFragment });
      }
    };
    pc.ondatachannel = (ev) => {}; // 控制端主动创建，不走此回调
    pc.onconnectionstatechange = () => {
      log('连接状态：' + pc.connectionState);
      if (pc.connectionState === 'connected') setState('已连接', 'on');
      if (pc.connectionState === 'failed' || pc.connectionState === 'disconnected') setState('连接中断', '');
    };

    dc = pc.createDataChannel('goDesk', { ordered: true });
    dc.onopen = () => { log('数据通道已打开'); setState('已连接', 'on'); };
    dc.onmessage = (ev) => onFrame(ev.data);
    dc.onclose = () => log('数据通道已关闭');

    const offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    send({ type: 'offer', sdp: offer.sdp });
    log('已发送 offer');
  }

  async function flushCandidates() {
    while (pendingCandidates.length) {
      const c = pendingCandidates.shift();
      try { await pc.addIceCandidate(c); } catch (e) { log('候选 flush 失败: ' + e.message); }
    }
  }

  function onFrame(data) {
    // 文本消息为控制消息（screen_size）；二进制为图像帧。
    if (typeof data === 'string') {
      try {
        const m = JSON.parse(data);
        if (m.type === 'screen_size') {
          els.sSize.textContent = `${m.width}×${m.height}`;
          log(`画面尺寸 ${m.width}×${m.height}`);
        }
      } catch (e) {}
      return;
    }
    // 判断图像格式：JPEG 以 FF D8 开头；H264 Annex-B 以 00 00 00 01 开头。
    const u8 = new Uint8Array(data);
    if (u8.length >= 2 && u8[0] === 0xFF && u8[1] === 0xD8) {
      if (els.sCodec.textContent !== 'JPEG') els.sCodec.textContent = 'JPEG';
      const blob = new Blob([data], { type: 'image/jpeg' });
      const url = URL.createObjectURL(blob);
      const img = els.screen;
      img.onload = () => URL.revokeObjectURL(url);
      img.src = url;
      img.style.display = 'block';
      els.placeholder.style.display = 'none';
      frameCount++;
      els.sFrames.textContent = frameCount;
      lastFrameAt = Date.now();
    } else if (u8.length >= 4 && u8[0] === 0 && u8[1] === 0 && u8[2] === 0 && u8[3] === 1) {
      if (els.sCodec.textContent !== 'H.264') {
        els.sCodec.textContent = 'H.264';
        log('收到 H.264 码流（Web 控制台仅渲染 JPEG；请切到 -codec jpeg 或使用原生客户端）');
      }
    }
  }

  // ---- 输入事件：归一化坐标 -> SendInput/CGEvent ----
  function normPos(e) {
    const r = els.screen.getBoundingClientRect();
    return {
      x: Math.max(0, Math.min(1, (e.clientX - r.left) / r.width)),
      y: Math.max(0, Math.min(1, (e.clientY - r.top) / r.height)),
    };
  }
  function sendData(type, extra) {
    if (!dc || dc.readyState !== 'open') return;
    dc.send(JSON.stringify(Object.assign({ type }, extra)));
  }
  els.stage.addEventListener('mousemove', (e) => { if (dc && dc.readyState === 'open') { const p = normPos(e); sendData('mouse_move', p); } });
  els.stage.addEventListener('mousedown', (e) => { const b = e.button === 0 ? 'left' : e.button === 2 ? 'right' : 'middle'; sendData('mouse_button', { button: b, down: true }); });
  els.stage.addEventListener('mouseup', (e) => { const b = e.button === 0 ? 'left' : e.button === 2 ? 'right' : 'middle'; sendData('mouse_button', { button: b, down: false }); });
  els.stage.addEventListener('contextmenu', (e) => e.preventDefault());
  els.stage.addEventListener('wheel', (e) => { sendData('mouse_scroll', { delta_x: e.deltaX, delta_y: e.deltaY }); e.preventDefault(); }, { passive: false });
  window.addEventListener('keydown', (e) => {
    if (!dc || dc.readyState !== 'open') return;
    sendData('key', { code: e.key.length === 1 ? e.key.toLowerCase() : e.key, down: true, text: e.key.length === 1 ? e.key : '' });
    if (['Tab', ' ', 'ArrowUp', 'ArrowDown'].includes(e.key)) e.preventDefault();
  });
  window.addEventListener('keyup', (e) => {
    if (!dc || dc.readyState !== 'open') return;
    sendData('key', { code: e.key.length === 1 ? e.key.toLowerCase() : e.key, down: false, text: '' });
  });

  function disconnect() {
    log('主动断开');
    try { send({ type: 'bye' }); } catch (e) {}
    if (dc) { dc.close(); dc = null; }
    if (pc) { pc.close(); pc = null; }
    if (ws) { ws.close(); ws = null; }
    resetUI();
  }
  function resetUI() {
    els.connect.disabled = false;
    els.disconnect.disabled = true;
    setState('未连接', '');
    els.screen.style.display = 'none';
    els.placeholder.style.display = 'block';
    els.sCodec.textContent = '-';
    els.sSize.textContent = '-';
  }

  // 帧率统计
  setInterval(() => {
    if (!lastFrameAt || Date.now() - lastFrameAt > 2000) { els.sFps.textContent = '0'; return; }
    // 用采样窗口近似：每秒统计增量
  }, 1000);
  fpsTimer = setInterval(() => {
    const cur = frameCount;
    setTimeout(() => { els.sFps.textContent = Math.max(0, frameCount - cur); }, 1000);
  }, 1000);

  els.connect.addEventListener('click', connect);
  els.disconnect.addEventListener('click', disconnect);
  els.target.addEventListener('keydown', (e) => { if (e.key === 'Enter') connect(); });
})();
