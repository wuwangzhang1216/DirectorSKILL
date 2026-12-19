'use strict';
const $ = (id) => document.getElementById(id);
const movie = $('movie'),
  player = $('player'),
  seek = $('seek');
const stateNames = {
  running: '制作中',
  ready: '已完成',
  failed: '导出失败',
  cancelled: '已停止',
  interrupted: '已中断',
};
let config,
  film,
  active,
  source,
  snapshot,
  pollTimer,
  loading = false;
const clock = (t) => '00:' + String(Math.floor(t || 0)).padStart(2, '0');
const text = (tag, value) => {
  const node = document.createElement(tag);
  node.textContent = value;
  return node;
};
const lens = (id) => config.styles.find((s) => s.id === id);
function error(e) {
  $('error').textContent = e.message || String(e);
}

async function api(url, data) {
  const res = await fetch(
    '/api/' + url,
    data
      ? {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(data),
        }
      : {},
  );
  const value = await res.json();
  if (!res.ok) throw new Error(value.error || '请求未完成');
  return value;
}

function tab(name) {
  if (name !== 'screen') movie.pause();
  for (const btn of document.querySelectorAll('[data-page]')) {
    const on = btn.dataset.page === name;
    btn.setAttribute('aria-pressed', on);
    $(btn.dataset.page).hidden = !on;
  }
}
document.querySelectorAll('[data-page]').forEach((b) => (b.onclick = () => tab(b.dataset.page)));

function play() {
  if (!source) return;
  if (movie.paused) movie.play().catch(error);
  else movie.pause();
}
$('toggle').onclick = movie.onclick = play;
function playback() {
  const paused = movie.paused;
  $('toggle').setAttribute('aria-label', paused ? '播放' : '暂停');
  $('toggle')
    .querySelector('use')
    .setAttribute('href', paused ? '#play' : '#pause');
  player.classList.toggle('playing', !paused);
}
movie.onplay = movie.onpause = playback;
function position() {
  const t = movie.currentTime;
  $('elapsed').textContent = clock(t);
  seek.value = t;
  seek.style.setProperty('--at', (100 * t) / seek.max + '%');
  const shots = film?.shots || [];
  [...$('strip').children].forEach((node, i) => {
    const current = t >= shots[i].start && (t < shots[i].end || i === shots.length - 1);
    node.setAttribute('aria-current', current);
  });
}
movie.ontimeupdate = position;
movie.onloadedmetadata = () => {
  seek.max = movie.duration;
  $('duration').textContent = clock(Math.round(movie.duration));
};
movie.onerror = () => {
  if (source) error('无法播放，请下载视频或检查本机的 H.264 播放支持。');
};
seek.oninput = () => {
  movie.currentTime = Number(seek.value);
  position();
};
$('sound').onclick = () => {
  movie.muted = !movie.muted;
  $('sound')
    .querySelector('use')
    .setAttribute('href', movie.muted ? '#muted' : '#volume');
  $('sound').setAttribute('aria-label', movie.muted ? '取消静音' : '静音');
};
$('full').onclick = async () => {
  try {
    if (document.fullscreenElement) await document.exitFullscreen();
    else if (player.requestFullscreen) await player.requestFullscreen();
    else movie.webkitEnterFullscreen();
  } catch (e) {
    error(e);
  }
};
player.onkeydown = (e) => {
  if (!source || e.target !== player) return;
  if (e.key === ' ') play();
  else if (e.key === 'ArrowRight') movie.currentTime += 1;
  else if (e.key === 'ArrowLeft') movie.currentTime -= 1;
  else return;
  e.preventDefault();
};

function thumbnails(url, frames) {
  if (snapshot) {
    snapshot.removeAttribute('src');
    snapshot.load();
  }
  if (!url || !frames.length) return;
  const video = (snapshot = document.createElement('video'));
  video.muted = true;
  video.playsInline = true;
  let i = 0;
  video.onloadedmetadata = () => {
    video.currentTime = frames[0].at;
  };
  video.onseeked = () => {
    if (snapshot !== video || i >= frames.length) return;
    const ctx = frames[i].canvas.getContext('2d');
    ctx.fillStyle = '#151515';
    ctx.fillRect(0, 0, 288, 162);
    const w = Math.min(288, (162 * video.videoWidth) / video.videoHeight);
    ctx.drawImage(video, (288 - w) / 2, 0, w, 162);
    if (++i < frames.length) video.currentTime = frames[i].at;
  };
  video.src = url;
}

function shotList() {
  const frames = [];
  $('strip').replaceChildren();
  $('rows').replaceChildren();
  if (!film.shots) $('rows').append(text('p', '暂无分镜。'));
  (film.shots || []).forEach((s, i) => {
    const jump = () => {
      tab('screen');
      movie.currentTime = s.start;
      position();
    };
    const row = document.createElement('button');
    row.disabled = !source;
    row.append(
      text('small', s.id + '    ·    ' + s.start.toFixed(2) + ' – ' + s.end.toFixed(2) + ' s'),
      text('b', s.beat),
      text('span', s.action),
      text('small', s.camera),
    );
    row.onclick = jump;
    $('rows').append(row);
    if (!source) return;
    const cut = document.createElement('button'),
      canvas = document.createElement('canvas');
    canvas.width = 288;
    canvas.height = 162;
    frames.push({ canvas, at: s.start + (s.end - s.start) * 0.62 });
    cut.title = s.beat + ' · ' + s.action;
    const info = document.createElement('span');
    info.append(
      text('b', s.beat),
      text('small', String(i + 1).padStart(2, '0') + '  ·  ' + Number((s.end - s.start).toFixed(2)) + ' 秒'),
    );
    cut.append(canvas, info);
    cut.onclick = jump;
    $('strip').append(cut);
  });
  thumbnails(source, frames);
  position();
}

function render(data) {
  const demo = data.id === 'demo',
    base = '/media/' + data.id + '/';
  const url = demo
    ? '/pond.mp4'
    : data.state === 'ready'
      ? base + 'final.mp4'
      : data.media.includes('preview.mp4')
        ? base + 'preview.mp4'
        : '';
  const changed =
    film?.id !== data.id || source !== url || JSON.stringify(film.shots) !== JSON.stringify(data.shots);
  film = data;
  $('heading').textContent = data.title || '新作品';
  $('scriptTitle').textContent = data.title || '剧情';
  $('scriptText').textContent = data.script || data.story;
  $('plan').hidden = !data.media.includes('director.md');
  $('plan').href = base + 'director.md';
  $('copyPath').hidden = demo;
  $('copyPath').title = config.folder + '/' + data.id;
  player.classList.toggle('portrait', data.size && data.size[1] > data.size[0]);
  $('spec').textContent = [
    demo ? '示例' : lens(data.style)?.name,
    data.size?.join(' × '),
    data.fps && data.fps + ' fps',
  ]
    .filter(Boolean)
    .join('   ·   ');
  $('progress').hidden = data.state === 'ready';
  $('stop').hidden = data.state !== 'running';
  const stage = url
    ? '小样可播放，正在导出成片'
    : data.media.includes('board.jpg')
      ? '分镜已生成，正在渲染小样'
      : data.shots
        ? '剧本已就绪，正在制作镜头'
        : '正在编排剧本和分镜';
  $('stage').title = data.id === 'demo' ? '' : config.folder + '/' + data.id + '.log';
  $('stage').textContent =
    data.state === 'running'
      ? stage + ' · ' + Math.max(0, Math.floor(Date.now() / 1000 - data.created)) + ' 秒'
      : data.error || stateNames[data.state];
  $('waiting').textContent = data.state === 'running' ? '制作完成后将自动显示视频' : '暂无可播放的视频';
  const showBoard = !url && data.media.includes('board.jpg');
  $('waiting').hidden = !!url || showBoard;
  $('boardImage').hidden = !showBoard;
  if (showBoard && !$('boardImage').src.endsWith(base + 'board.jpg'))
    $('boardImage').src = base + 'board.jpg';
  movie.hidden = $('controls').hidden = !url;
  document.querySelector('.stripHead').hidden = !url;
  if (source !== url) {
    source = url;
    movie.pause();
    if (url) {
      movie.src = url;
      $('save').href = url;
      $('save').download = (data.title || '短片') + (data.state === 'ready' ? '' : '-预览') + '.mp4';
    } else {
      $('save').removeAttribute('href');
      movie.removeAttribute('src');
      movie.load();
    }
  }
  if (changed) shotList();
}

function updateForm() {
  $('lens').textContent = lens($('style').value).intro;
  $('make').disabled = loading || !!active || !!config.missing.length;
  $('make').firstChild.textContent = active ? '查看制作进度' : '开始制作';
  $('make').formNoValidate = !!active;
  if (active && film?.id !== active) $('make').disabled = false;
}

async function openFilm(id, fill = false) {
  try {
    const data = id === 'demo' ? config.demo : await api('films/' + id);
    if (fill && data.story) {
      $('story').value = data.story;
      $('style').value = data.style;
      $('aspectRatio').value = data.aspect;
      $('seconds').value = data.seconds;
    }
    $('shelf').close();
    tab('screen');
    render(data);
    updateForm();
  } catch (e) {
    error(e);
  }
}

async function poll() {
  clearTimeout(pollTimer);
  if (!active) return;
  try {
    const job = await api('films/' + active);
    if (film?.id === job.id) render(job);
    if (film?.id !== job.id && job.state === 'ready')
      $('notice').textContent = '新片已完成，可在作品库查看。';
    if (job.state !== 'running') active = null;
    updateForm();
  } catch (e) {
    error(e);
  }
  if (active) pollTimer = setTimeout(poll, 2000);
}

$('compose').onsubmit = async (e) => {
  e.preventDefault();
  if (active) return openFilm(active);
  $('error').textContent = '';
  $('notice').textContent = '剧情交给 Codex 编排，动画在本机渲染。';
  loading = true;
  updateForm();
  try {
    const data = await api('films', {
      story: $('story').value,
      style: $('style').value,
      seconds: Number($('seconds').value),
      aspect: $('aspectRatio').value,
    });
    active = data.id;
    await openFilm(active);
    $('viewer').scrollIntoView();
    poll();
  } catch (e) {
    error(e);
  } finally {
    loading = false;
    updateForm();
  }
};
$('stop').onclick = async () => {
  try {
    await api('films/' + film.id + '/cancel', {});
    await poll();
  } catch (e) {
    error(e);
  }
};
$('copyPath').onclick = async () => {
  const button = $('copyPath');
  try {
    await navigator.clipboard.writeText(button.title);
    button.textContent = '已复制';
    setTimeout(() => {
      button.textContent = '复制工程路径';
    }, 1500);
  } catch {
    window.prompt('工程路径', button.title);
  }
};
$('style').onchange = updateForm;
$('demo').onclick = () => openFilm('demo');
$('clear').onclick = () => {
  $('story').value = '';
  $('error').textContent = '';
  $('story').focus();
};
$('dismiss').onclick = () => $('shelf').close();
$('titleButton').onclick = $('library').onclick = async () => {
  try {
    const films = await api('films');
    $('history').replaceChildren();
    for (const job of [...films, config.demo]) {
      const row = document.createElement('button');
      const info =
        job.id === 'demo'
          ? '示例 · 10 秒'
          : [
              stateNames[job.state],
              lens(job.style)?.name,
              job.seconds + ' 秒',
              new Date(job.created * 1000).toLocaleString('zh-CN'),
            ].join(' · ');
      row.append(text('span', job.title || job.story.slice(0, 34)), text('small', info));
      row.onclick = () => openFilm(job.id, true);
      $('history').append(row);
    }
    $('shelf').showModal();
  } catch (e) {
    error(e);
  }
};

async function init() {
  config = await api('config');
  for (const style of config.styles) $('style').add(new Option(style.name, style.id));
  for (const aspect of config.aspects) $('aspectRatio').add(new Option(aspect, aspect));
  for (const n of config.lengths) $('seconds').add(new Option(n + ' 秒', n));
  $('seconds').value = 10;
  $('style').value = 'wong_kar_wai';
  $('folder').textContent = '工程位置  ' + config.folder;
  if (config.missing.length) $('notice').textContent = '缺少本机工具  ' + config.missing.join('、');
  const jobs = await api('films');
  active = jobs.find((j) => j.state === 'running')?.id;
  await openFilm(active || jobs.find((j) => j.state === 'ready')?.id || 'demo', true);
  poll();
}
init().catch(error);
