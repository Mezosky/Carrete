import Foundation

/// Reescalado en tiempo real para los reproductores web. Corre en la GPU con WebGL, sobre
/// el <video> de la página: un paso bicúbico (Catmull-Rom) al tamaño final y un paso RCAS,
/// el afilado adaptativo al contraste de FSR 1. Solo cambia cómo se dibuja el video en
/// pantalla; no guarda ni copia nada.
enum Upscaler {
    static let script = #"""
(function () {
  if (window.__carreteUpscale) return;

  // Paso 1: reescalado bicúbico Catmull-Rom (9 lecturas bilineales).
  // Paso 2: RCAS, el afilado adaptativo al contraste de FSR 1.
  var VS = 'attribute vec2 p; varying vec2 uv; void main(){ uv = p*0.5+0.5; gl_Position = vec4(p,0.0,1.0); }';

  var FS_BICUBIC = [
    'precision highp float;',
    'varying vec2 uv; uniform sampler2D t; uniform vec2 size;',
    'void main(){',
    '  vec2 sp = uv*size;',
    '  vec2 p1 = floor(sp-0.5)+0.5;',
    '  vec2 f = sp-p1;',
    '  vec2 w0 = f*(-0.5+f*(1.0-0.5*f));',
    '  vec2 w1 = 1.0+f*f*(-2.5+1.5*f);',
    '  vec2 w2 = f*(0.5+f*(2.0-1.5*f));',
    '  vec2 w3 = f*f*(-0.5+0.5*f);',
    '  vec2 w12 = w1+w2;',
    '  vec2 o12 = w2/w12;',
    '  vec2 t0 = (p1-1.0)/size;',
    '  vec2 t3 = (p1+2.0)/size;',
    '  vec2 t12 = (p1+o12)/size;',
    '  vec3 c = vec3(0.0);',
    '  c += texture2D(t, vec2(t0.x,  t0.y)).rgb  * (w0.x*w0.y);',
    '  c += texture2D(t, vec2(t12.x, t0.y)).rgb  * (w12.x*w0.y);',
    '  c += texture2D(t, vec2(t3.x,  t0.y)).rgb  * (w3.x*w0.y);',
    '  c += texture2D(t, vec2(t0.x,  t12.y)).rgb * (w0.x*w12.y);',
    '  c += texture2D(t, vec2(t12.x, t12.y)).rgb * (w12.x*w12.y);',
    '  c += texture2D(t, vec2(t3.x,  t12.y)).rgb * (w3.x*w12.y);',
    '  c += texture2D(t, vec2(t0.x,  t3.y)).rgb  * (w0.x*w3.y);',
    '  c += texture2D(t, vec2(t12.x, t3.y)).rgb  * (w12.x*w3.y);',
    '  c += texture2D(t, vec2(t3.x,  t3.y)).rgb  * (w3.x*w3.y);',
    '  gl_FragColor = vec4(clamp(c,0.0,1.0),1.0);',
    '}'
  ].join('\n');

  var FS_RCAS = [
    'precision highp float;',
    'varying vec2 uv; uniform sampler2D t; uniform vec2 px; uniform float sharp;',
    'void main(){',
    '  vec3 e = texture2D(t, uv).rgb;',
    '  vec3 b = texture2D(t, uv+vec2(0.0,-px.y)).rgb;',
    '  vec3 d = texture2D(t, uv+vec2(-px.x,0.0)).rgb;',
    '  vec3 f = texture2D(t, uv+vec2(px.x,0.0)).rgb;',
    '  vec3 h = texture2D(t, uv+vec2(0.0,px.y)).rgb;',
    '  vec3 mn = min(min(b,d),min(f,h));',
    '  vec3 mx = max(max(b,d),max(f,h));',
    '  vec3 hitMin = min(mn,e)/max(4.0*mx, vec3(0.0001));',
    '  vec3 hitMax = (1.0-max(mx,e))/min(4.0*mn-4.0, vec3(-0.0001));',
    '  vec3 lobeRGB = max(-hitMin, hitMax);',
    '  float lobe = max(-0.1875, min(max(lobeRGB.r, max(lobeRGB.g, lobeRGB.b)), 0.0))*sharp;',
    '  vec3 c = (lobe*(b+d+f+h)+e)/(4.0*lobe+1.0);',
    '  gl_FragColor = vec4(clamp(c,0.0,1.0),1.0);',
    '}'
  ].join('\n');

  var S = {
    on: false, fit: 'contain', zoom: 1, sharp: 0.85,
    video: null, canvas: null, gl: null, error: null,
    prog1: null, prog2: null, srcTex: null, fbo: null, fboTex: null, fboW: 0, fboH: 0,
    watch: null, ro: null, frames: 0, dw: 0, dh: 0, gen: 0
  };

  function findVideo() {
    var v = document.querySelector('video#video');
    if (v) return v;
    var best = null, area = 0, list = document.querySelectorAll('video');
    for (var i = 0; i < list.length; i++) {
      var a = list[i].offsetWidth * list[i].offsetHeight;
      if (a > area) { area = a; best = list[i]; }
    }
    return best;
  }

  function compile(gl, type, src) {
    var sh = gl.createShader(type);
    gl.shaderSource(sh, src);
    gl.compileShader(sh);
    if (!gl.getShaderParameter(sh, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(sh) || 'shader');
    return sh;
  }

  function program(gl, fs) {
    var pr = gl.createProgram();
    gl.attachShader(pr, compile(gl, gl.VERTEX_SHADER, VS));
    gl.attachShader(pr, compile(gl, gl.FRAGMENT_SHADER, fs));
    gl.bindAttribLocation(pr, 0, 'p');
    gl.linkProgram(pr);
    if (!gl.getProgramParameter(pr, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(pr) || 'link');
    return pr;
  }

  function texture(gl) {
    var tx = gl.createTexture();
    gl.bindTexture(gl.TEXTURE_2D, tx);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    return tx;
  }

  function setup() {
    var canvas = document.createElement('canvas');
    canvas.id = 'carrete-upscale';
    canvas.style.cssText = 'position:absolute;display:block;pointer-events:none;background:#000;';
    var gl = canvas.getContext('webgl', { alpha: false, antialias: false, depth: false, stencil: false, preserveDrawingBuffer: false });
    if (!gl) throw new Error('WebGL no disponible');
    S.canvas = canvas; S.gl = gl;
    S.prog1 = program(gl, FS_BICUBIC);
    S.prog2 = program(gl, FS_RCAS);
    var buf = gl.createBuffer();
    gl.bindBuffer(gl.ARRAY_BUFFER, buf);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
    S.srcTex = texture(gl);
    S.fboTex = texture(gl);
    S.fbo = gl.createFramebuffer();
    gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, true);
  }

  function place() {
    var v = S.video, c = S.canvas;
    if (!v || !c) return;
    if (c.previousElementSibling !== v) v.insertAdjacentElement('afterend', c);
    var w = v.offsetWidth, h = v.offsetHeight, dpr = window.devicePixelRatio || 1;
    c.style.left = v.offsetLeft + 'px';
    c.style.top = v.offsetTop + 'px';
    c.style.width = w + 'px';
    c.style.height = h + 'px';
    var cw = Math.max(1, Math.round(w * dpr)), ch = Math.max(1, Math.round(h * dpr));
    if (c.width !== cw || c.height !== ch) { c.width = cw; c.height = ch; }
  }

  function draw() {
    var v = S.video, gl = S.gl, c = S.canvas;
    if (!S.on || !v || !gl || v.readyState < 2 || !v.videoWidth) return;
    place();
    var vw = v.videoWidth, vh = v.videoHeight, cw = c.width, ch = c.height;
    var k = S.fit === 'cover' ? Math.max(cw / vw, ch / vh) : Math.min(cw / vw, ch / vh);
    k *= S.zoom;
    var dw = Math.max(1, Math.round(vw * k)), dh = Math.max(1, Math.round(vh * k));
    var limit = Math.min(4096, gl.getParameter(gl.MAX_TEXTURE_SIZE));
    var shrink = Math.min(1, limit / Math.max(dw, dh));
    var fw = Math.max(1, Math.round(dw * shrink)), fh = Math.max(1, Math.round(dh * shrink));
    S.dw = dw; S.dh = dh;

    try {
      gl.activeTexture(gl.TEXTURE0);
      gl.bindTexture(gl.TEXTURE_2D, S.srcTex);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, gl.RGB, gl.UNSIGNED_BYTE, v);
    } catch (err) {
      S.error = String(err);
      disable();
      return;
    }

    if (fw !== S.fboW || fh !== S.fboH) {
      gl.bindTexture(gl.TEXTURE_2D, S.fboTex);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGB, fw, fh, 0, gl.RGB, gl.UNSIGNED_BYTE, null);
      gl.bindFramebuffer(gl.FRAMEBUFFER, S.fbo);
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, S.fboTex, 0);
      S.fboW = fw; S.fboH = fh;
    }

    // Paso 1: bicúbico al tamaño final.
    gl.bindFramebuffer(gl.FRAMEBUFFER, S.fbo);
    gl.viewport(0, 0, fw, fh);
    gl.useProgram(S.prog1);
    gl.bindTexture(gl.TEXTURE_2D, S.srcTex);
    gl.uniform1i(gl.getUniformLocation(S.prog1, 't'), 0);
    gl.uniform2f(gl.getUniformLocation(S.prog1, 'size'), vw, vh);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);

    // Paso 2: RCAS hacia la pantalla, centrado.
    gl.bindFramebuffer(gl.FRAMEBUFFER, null);
    gl.viewport(0, 0, cw, ch);
    gl.clearColor(0, 0, 0, 1);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.viewport(Math.round((cw - dw) / 2), Math.round((ch - dh) / 2), dw, dh);
    gl.useProgram(S.prog2);
    gl.bindTexture(gl.TEXTURE_2D, S.fboTex);
    gl.uniform1i(gl.getUniformLocation(S.prog2, 't'), 0);
    gl.uniform2f(gl.getUniformLocation(S.prog2, 'px'), 1 / fw, 1 / fh);
    gl.uniform1f(gl.getUniformLocation(S.prog2, 'sharp'), S.sharp);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    S.frames++;
  }

  // `gen` invalida los ciclos viejos cuando cambia el <video> o se apaga el reescalado.
  function loop(gen) {
    if (!S.on || gen !== S.gen) return;
    draw();
    var v = S.video, next = function () { loop(gen); };
    if (v && v.requestVideoFrameCallback) v.requestVideoFrameCallback(next);
    else requestAnimationFrame(next);
  }

  function attach(v) {
    S.video = v;
    S.gen++;
    if (S.ro) { S.ro.disconnect(); S.ro = null; }
    if (!v) return;
    if (window.ResizeObserver) {
      S.ro = new ResizeObserver(function () { draw(); });
      S.ro.observe(v);
    }
    place();
    loop(S.gen);
  }

  function enable() {
    try {
      if (!S.gl) setup();
    } catch (err) {
      S.error = String(err);
      S.on = false;
      return;
    }
    S.error = null;
    S.on = true;
    attach(findVideo());
    if (!S.watch) {
      // El player puede reemplazar el <video>; se vuelve a buscar cada segundo.
      S.watch = setInterval(function () {
        if (!S.on) return;
        var v = findVideo();
        if (v !== S.video) attach(v); else draw();
      }, 1000);
    }
  }

  function disable() {
    S.on = false;
    S.gen++;
    if (S.watch) { clearInterval(S.watch); S.watch = null; }
    if (S.ro) { S.ro.disconnect(); S.ro = null; }
    if (S.canvas && S.canvas.parentNode) S.canvas.parentNode.removeChild(S.canvas);
    S.video = null;
  }

  window.__carreteUpscale = {
    set: function (cfg) {
      S.fit = cfg.fit === 'cover' ? 'cover' : 'contain';
      S.zoom = cfg.zoom > 0 ? cfg.zoom : 1;
      if (cfg.on && !S.on) enable();
      else if (!cfg.on && S.on) disable();
      else if (S.on) draw();
      return this.status();
    },
    status: function () {
      var v = S.video;
      return {
        on: S.on, error: S.error, frames: S.frames,
        source: v ? [v.videoWidth, v.videoHeight] : null,
        output: [S.dw, S.dh]
      };
    }
  };
})();
"""#
}
