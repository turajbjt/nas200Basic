/* Linksys NAS200 Basic — Client Controller (Zero Dependencies, DOM-safe) */
(() => {
  'use strict';

  const state = {
    csrf: '',
    user: '',
    view: 'status',
    filesPath: '',
    mediaCat: 'all',
  };

  const $ = (sel) => document.querySelector(sel);
  const $$ = (sel) => Array.from(document.querySelectorAll(sel));

  // --- Utilities ---

  function toast(msg) {
    const el = $('#toast');
    el.textContent = msg;
    el.hidden = false;
    clearTimeout(toast._t);
    toast._t = setTimeout(() => { el.hidden = true; }, 3600);
  }

  function fmtBytes(b) {
    const n = Number(b) || 0;
    if (n < 1024) return `${n} B`;
    if (n < 1048576) return `${(n / 1024).toFixed(1)} KiB`;
    if (n < 1073741824) return `${(n / 1048576).toFixed(1)} MiB`;
    return `${(n / 1073741824).toFixed(2)} GiB`;
  }

  function fmtKB(kb) { return fmtBytes((Number(kb) || 0) * 1024); }

  function clearEl(el) { while (el.firstChild) el.removeChild(el.firstChild); }

  function mk(tag, attrs = {}, text = '') {
    const el = document.createElement(tag);
    for (const [k, v] of Object.entries(attrs)) {
      if (k === 'class') el.className = v;
      else if (v !== null && v !== undefined) el.setAttribute(k, String(v));
    }
    if (text !== '') el.textContent = text;
    return el;
  }

  async function apiGet(action, params = {}) {
    const qs = new URLSearchParams({ action, ...params });
    const res = await fetch(`/cgi-bin/api?${qs.toString()}`, { credentials: 'same-origin' });
    const data = await res.json();
    if (res.status === 401) { showLogin(); throw new Error('Session expired'); }
    if (!data.ok) throw new Error(data.error || 'Request failed');
    return data;
  }

  async function apiPost(action, fields = {}) {
    const body = new URLSearchParams(fields);
    const res = await fetch(`/cgi-bin/api?action=${encodeURIComponent(action)}`, {
      method: 'POST',
      credentials: 'same-origin',
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'X-CSRF-Token': state.csrf,
      },
      body: body.toString(),
    });
    const data = await res.json();
    if (res.status === 401) { showLogin(); throw new Error('Session expired'); }
    if (!data.ok) throw new Error(data.error || 'Operation failed');
    return data;
  }

  function confirmModal(title, message, okLabel = 'Confirm') {
    const dlg = $('#confirm-dialog');
    $('#confirm-title').textContent = title;
    $('#confirm-message').textContent = message;
    $('#confirm-ok-btn').textContent = okLabel;
    dlg.returnValue = '';
    return new Promise((resolve) => {
      dlg.addEventListener('close', () => {
        const accepted = dlg.returnValue === 'confirm';
        dlg.returnValue = '';
        resolve(accepted);
      }, { once: true });
      dlg.showModal();
    });
  }

  // Fallback light-dismiss for browsers without <dialog closedby="any">
  if (!('closedBy' in HTMLDialogElement.prototype)) {
    const outside = (e, d) => {
      const r = d.getBoundingClientRect();
      return e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom;
    };
    for (const d of $$('dialog[closedby="any"]')) {
      let downOut = false;
      d.addEventListener('pointerdown', (e) => { downOut = outside(e, d); });
      d.addEventListener('pointerup', (e) => { if (downOut && outside(e, d)) d.close(); });
    }
  }

  // --- Auth & Navigation ---

  function showLogin() {
    $('#app-shell').hidden = true;
    $('#login-view').hidden = false;
    $('#login-pass').value = '';
    $('#login-pass').focus();
  }

  function showApp() {
    $('#login-view').hidden = true;
    $('#app-shell').hidden = false;
    switchView(state.view);
  }

  async function initAuth() {
    try {
      const st = await fetch('/cgi-bin/api?action=auth_status', { credentials: 'same-origin' }).then((r) => r.json());
      if (st.authenticated) {
        state.csrf = st.csrf || '';
        state.user = st.user || 'admin';
        showApp();
      } else {
        showLogin();
      }
    } catch {
      showLogin();
    }
  }

  function switchView(name) {
    state.view = name;
    $$('.view').forEach((v) => { v.hidden = v.id !== `view-${name}`; });
    $$('.nav-item').forEach((b) => {
      const active = b.dataset.view === name;
      b.classList.toggle('active', active);
      if (active) b.setAttribute('aria-current', 'page');
      else b.removeAttribute('aria-current');
    });
    $('#sidebar').classList.remove('open');
    $('#nav-toggle').setAttribute('aria-expanded', 'false');

    const loaders = {
      status: loadStatus,
      files: () => loadFiles(state.filesPath),
      media: () => loadMedia(state.mediaCat),
      downloads: loadDownloads,
      users: loadUsers,
      shares: loadShares,
      disks: loadDisks,
      backup: loadBackups,
      system: loadSettings,
      firmware: loadLogs,
    };
    if (loaders[name]) loaders[name]().catch((e) => toast(e.message));
  }

  // --- View Loaders ---

  async function loadStatus() {
    const d = await apiGet('status');
    $('#top-hostname').textContent = d.hostname;
    $('#top-version').textContent = `v${d.version}`;
    const banner = $('#default-pw-banner');
    if (banner) banner.hidden = !d.default_password;

    const setKV = (id, rows) => {
      const dl = $(id);
      clearEl(dl);
      for (const [k, v] of rows) {
        dl.append(mk('dt', {}, k), mk('dd', {}, v || '—'));
      }
    };

    setKV('#kv-device', [
      ['Server Name', d.hostname],
      ['Firmware', `v${d.version} (${d.build_date})`],
      ['Kernel', d.kernel],
      ['System Time', d.date],
      ['NTP', d.ntp_status],
    ]);

    const sb = $('#service-badges');
    clearEl(sb);
    sb.append(
      mk('span', { class: 'badge badge-ok' }, 'HTTPS :443'),
      mk('span', { class: `badge ${d.services.ssh ? 'badge-ok' : 'badge-off'}` }, d.services.ssh ? 'SSH / SFTP On' : 'SSH Off'),
      mk('span', { class: `badge ${d.services.smb ? 'badge-ok' : 'badge-off'}` }, d.services.smb ? 'SMB2/SMB3 On' : 'SMB Off'),
    );

    setKV('#kv-net', [
      ['IP Address', d.ip],
      ['MAC Address', d.mac],
      ['Workgroup', d.workgroup],
      ['USB Port 1', d.usb1],
      ['USB Port 2', d.usb2],
      ['DDNS', d.ddns_status],
    ]);

    const ramPct = d.mem_total_kb ? Math.round((d.mem_used_kb / d.mem_total_kb) * 100) : 0;
    const swapPct = d.swap_total_kb ? Math.round((d.swap_used_kb / d.swap_total_kb) * 100) : 0;
    $('#prog-ram').value = ramPct;
    $('#txt-ram').textContent = `${fmtKB(d.mem_used_kb)} / ${fmtKB(d.mem_total_kb)} (${ramPct}%)`;
    $('#prog-swap').value = swapPct;
    $('#txt-swap').textContent = `${fmtKB(d.swap_used_kb)} / ${fmtKB(d.swap_total_kb)} (${swapPct}%)`;

    setKV('#kv-perf', [
      ['Uptime', d.uptime],
      ['Load Avg', d.load],
    ]);

    const tb = $('#tbl-volumes');
    clearEl(tb);
    if (!d.volumes.length) {
      const tr = mk('tr');
      tr.append(mk('td', { colspan: 6, class: 'muted' }, 'No storage volumes mounted. Attach SATA or USB drives.'));
      tb.append(tr);
    } else {
      for (const v of d.volumes) {
        const tr = mk('tr');
        tr.append(
          mk('th', {}, v.name),
          mk('td', {}, v.device),
          mk('td', {}, v.fstype),
          mk('td', {}, fmtKB(v.used_kb)),
          mk('td', {}, fmtKB(v.avail_kb)),
          mk('td', {}, `${v.pct}%`),
        );
        tb.append(tr);
      }
    }
    $('#pre-raid').textContent = d.raid || 'No RAID arrays configured.';
  }

  async function loadFiles(path = '') {
    const d = await apiGet('files_list', { path });
    state.filesPath = d.path || '';
    $('#txt-files-path').textContent = `/${state.filesPath}`;
    const tb = $('#tbl-files');
    clearEl(tb);

    if (!d.items.length) {
      const tr = mk('tr');
      tr.append(mk('td', { colspan: 4, class: 'muted' }, state.filesPath ? 'Empty folder' : 'No shared folders available yet.'));
      tb.append(tr);
      return;
    }

    const sorted = [...d.items].sort((a, b) => (a.type === b.type ? a.name.localeCompare(b.name) : a.type === 'dir' ? -1 : 1));
    for (const item of sorted) {
      const rel = state.filesPath ? `${state.filesPath}/${item.name}` : item.name;
      const tr = mk('tr');
      const nameTd = mk('td');
      if (item.type === 'dir') {
        const btn = mk('button', { type: 'button', class: 'btn-ghost btn-sm' }, `📁 ${item.name}`);
        btn.addEventListener('click', () => loadFiles(rel));
        nameTd.append(btn);
      } else {
        nameTd.textContent = item.name;
      }

      const actTd = mk('td', { class: 'actions' });
      if (item.type === 'file') {
        const a = mk('a', {
          class: 'btn-secondary btn-sm',
          href: `/cgi-bin/stream?path=${encodeURIComponent(rel)}&download=1`,
        }, 'Download');
        actTd.append(a);
      }
      if (state.filesPath) {
        const del = mk('button', { type: 'button', class: 'btn-danger btn-sm' }, 'Delete');
        del.addEventListener('click', async () => {
          if (!(await confirmModal('Delete Item', `Permanently delete "${item.name}"?`, 'Delete'))) return;
          await apiPost('files_delete', { path: rel });
          toast(`Deleted ${item.name}`);
          loadFiles(state.filesPath);
        });
        actTd.append(del);
      }

      tr.append(nameTd, mk('td', {}, item.type === 'dir' ? 'Folder' : 'File'), mk('td', {}, item.type === 'dir' ? '—' : fmtBytes(item.size)), actTd);
      tb.append(tr);
    }
  }

  async function loadMedia(cat = 'all') {
    state.mediaCat = cat;
    $$('.media-filter').forEach((b) => b.classList.toggle('active', b.dataset.cat === cat));
    const d = await apiGet('media_list', { category: cat });
    const grid = $('#media-grid');
    clearEl(grid);
    if (!d.items.length) {
      grid.append(mk('p', { class: 'muted' }, 'No media files found in shared folders.'));
      return;
    }
    for (const item of d.items) {
      const url = `/cgi-bin/stream?path=${encodeURIComponent(item.path)}`;
      const card = mk('button', { type: 'button', class: 'media-card' });
      const thumb = mk('div', { class: 'media-thumb' });
      if (item.type === 'photo') {
        thumb.append(mk('img', { src: url, alt: item.name, loading: 'lazy' }));
      } else {
        thumb.append(mk('span', { class: 'badge' }, item.type === 'audio' ? 'AUDIO' : 'VIDEO'));
      }
      card.append(thumb, mk('div', { class: 'media-meta', title: item.name }, item.name));
      card.addEventListener('click', () => openMediaItem(item, url));
      grid.append(card);
    }
  }

  function openMediaItem(item, url) {
    if (item.type === 'audio') {
      $('#audio-player-bar').hidden = false;
      $('#audio-title').textContent = item.name;
      const au = $('#audio-el');
      au.src = url;
      au.play().catch(() => {});
      return;
    }
    const dlg = $('#media-dialog');
    $('#media-dialog-title').textContent = item.name;
    const body = $('#media-dialog-body');
    clearEl(body);
    if (item.type === 'photo') {
      body.append(mk('img', { src: url, alt: item.name }));
    } else {
      const vid = mk('video', { src: url, controls: '', autoplay: '' });
      body.append(vid);
      dlg.addEventListener('close', () => { vid.pause(); vid.removeAttribute('src'); }, { once: true });
    }
    dlg.showModal();
  }

  async function loadDownloads() {
    const [dl, sh] = await Promise.all([apiGet('downloads_list'), apiGet('shares_list')]);
    const sel = $('#dl-share');
    clearEl(sel);
    const shares = sh.shares.length ? sh.shares.map((s) => s.name) : ['Public'];
    for (const s of shares) sel.append(mk('option', { value: s }, s));

    const tb = $('#tbl-downloads');
    clearEl(tb);
    if (!dl.items.length) {
      const tr = mk('tr');
      tr.append(mk('td', { colspan: 5, class: 'muted' }, 'No downloads queued.'));
      tb.append(tr);
      return;
    }
    for (const item of dl.items) {
      const tr = mk('tr');
      const act = mk('td');
      if (item.status === 'downloading') {
        const b = mk('button', { type: 'button', class: 'btn-danger btn-sm' }, 'Cancel');
        b.addEventListener('click', async () => {
          await apiPost('downloads_cancel', { id: item.id });
          toast('Download cancelled');
          loadDownloads();
        });
        act.append(b);
      } else {
        act.textContent = '—';
      }
      tr.append(
        mk('td', { title: item.url }, item.file),
        mk('td', {}, item.status),
        mk('td', {}, fmtBytes(item.size)),
        mk('td', {}, item.started),
        act,
      );
      tb.append(tr);
    }
  }

  async function loadUsers() {
    const d = await apiGet('users_list');
    $('#txt-ssh-keys').value = d.ssh_keys || '';
    const tb = $('#tbl-users');
    clearEl(tb);
    if (!d.users.length) {
      const tr = mk('tr');
      tr.append(mk('td', { colspan: 3, class: 'muted' }, 'No additional NAS users configured.'));
      tb.append(tr);
      return;
    }
    for (const u of d.users) {
      const tr = mk('tr');
      const act = mk('td');
      const del = mk('button', { type: 'button', class: 'btn-danger btn-sm' }, 'Delete');
      del.addEventListener('click', async () => {
        if (!(await confirmModal('Delete User', `Remove NAS user "${u.username}"?`, 'Delete'))) return;
        await apiPost('users_delete', { username: u.username });
        toast(`Removed user ${u.username}`);
        loadUsers();
      });
      act.append(del);
      tr.append(mk('th', {}, u.username), mk('td', {}, u.description || '—'), act);
      tb.append(tr);
    }
  }

  async function loadShares() {
    const d = await apiGet('shares_list');
    const sel = $('#sh-vol');
    clearEl(sel);
    if (!d.volumes.length) {
      sel.append(mk('option', { value: '' }, 'No mounted volumes'));
    } else {
      for (const v of d.volumes) sel.append(mk('option', { value: v }, v));
    }
    const tb = $('#tbl-shares');
    clearEl(tb);
    if (!d.shares.length) {
      const tr = mk('tr');
      tr.append(mk('td', { colspan: 6, class: 'muted' }, 'No shares configured.'));
      tb.append(tr);
      return;
    }
    for (const s of d.shares) {
      const tr = mk('tr');
      const act = mk('td');
      const del = mk('button', { type: 'button', class: 'btn-danger btn-sm' }, 'Remove');
      del.addEventListener('click', async () => {
        if (!(await confirmModal('Remove Share', `Unshare "${s.name}" (files on disk are kept)?`, 'Remove'))) return;
        await apiPost('shares_delete', { name: s.name });
        toast(`Removed share ${s.name}`);
        loadShares();
      });
      act.append(del);
      tr.append(
        mk('th', {}, s.name),
        mk('td', {}, s.path),
        mk('td', {}, s.guest ? 'Yes' : 'No'),
        mk('td', {}, s.rw_users || '—'),
        mk('td', {}, s.ro_users || '—'),
        act,
      );
      tb.append(tr);
    }
  }

  async function loadDisks() {
    const d = await apiGet('disks_info');
    $('#dp-standby').value = d.standby_minutes;
    $('#dp-thresh').value = d.disk_full_threshold;
    $('#dp-fansmart').checked = Boolean(d.fan_smart);

    const tb = $('#tbl-disks');
    clearEl(tb);
    if (!d.disks.length) {
      const tr = mk('tr');
      tr.append(mk('td', { colspan: 7, class: 'muted' }, 'No internal SATA disks detected.'));
      tb.append(tr);
      return;
    }
    for (const dk of d.disks) {
      const tr = mk('tr');
      const act = mk('td');
      const chk = mk('button', { type: 'button', class: 'btn-secondary btn-sm' }, 'Scandisk');
      chk.addEventListener('click', async () => {
        toast(`Running filesystem check on ${dk.dev}1...`);
        const r = await apiPost('disks_util', { op: 'fsck', device: `${dk.dev}1` });
        toast(r.output ? r.output.slice(0, 120) : 'Filesystem check finished');
      });
      act.append(chk);
      tr.append(
        mk('th', {}, dk.dev),
        mk('td', {}, dk.model),
        mk('td', {}, `${(dk.size_mb / 1024).toFixed(1)} GB`),
        mk('td', {}, dk.smart),
        mk('td', {}, dk.temp !== 'N/A' ? `${dk.temp} °C` : 'N/A'),
        mk('td', {}, dk.state),
        act,
      );
      tb.append(tr);
    }
  }

  async function loadBackups() {
    const d = await apiGet('backups_list');
    $('#pre-bkp-log').textContent = d.log || 'No backup runs logged yet.';
    const tb = $('#tbl-backups');
    clearEl(tb);
    if (!d.jobs.length) {
      const tr = mk('tr');
      tr.append(mk('td', { colspan: 5, class: 'muted' }, 'No scheduled backup jobs.'));
      tb.append(tr);
      return;
    }
    for (const j of d.jobs) {
      const tr = mk('tr');
      const act = mk('td', { class: 'actions' });
      const runBtn = mk('button', { type: 'button', class: 'btn-secondary btn-sm' }, 'Run Now');
      runBtn.addEventListener('click', async () => {
        await apiPost('backups_run', { id: j.id });
        toast(`Started backup "${j.name}"`);
      });
      const delBtn = mk('button', { type: 'button', class: 'btn-danger btn-sm' }, 'Delete');
      delBtn.addEventListener('click', async () => {
        await apiPost('backups_delete', { id: j.id });
        toast(`Deleted backup "${j.name}"`);
        loadBackups();
      });
      act.append(runBtn, delBtn);
      tr.append(mk('th', {}, j.name), mk('td', {}, j.schedule), mk('td', {}, j.src), mk('td', {}, j.dst), act);
      tb.append(tr);
    }
  }

  async function loadSettings() {
    const d = await apiGet('settings_get');
    const s = d.settings || {};
    const form = $('#form-settings');
    for (const el of form.elements) {
      if (!el.name || !(el.name in s)) continue;
      if (el.type === 'checkbox') el.checked = s[el.name] === '1';
      else el.value = s[el.name];
    }
  }

  async function loadLogs() {
    const d = await apiGet('logs');
    $('#pre-logs').textContent = d.logs || '(empty)';
  }

  // --- Event Wiring ---

  $('#login-form').addEventListener('submit', async (e) => {
    e.preventDefault();
    $('#login-error').textContent = '';
    const fd = new FormData(e.currentTarget);
    try {
      const res = await fetch('/cgi-bin/api?action=login', {
        method: 'POST',
        credentials: 'same-origin',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams(fd).toString(),
      });
      const data = await res.json();
      if (!data.ok) {
        $('#login-error').textContent = data.error || 'Sign-in failed';
        return;
      }
      state.csrf = data.csrf;
      state.user = data.user;
      showApp();
    } catch {
      $('#login-error').textContent = 'Connection error';
    }
  });

  $$('.pw-toggle').forEach((btn) => {
    btn.addEventListener('click', () => {
      const inp = document.getElementById(btn.dataset.target);
      const showing = inp.type === 'text';
      inp.type = showing ? 'password' : 'text';
      btn.setAttribute('aria-pressed', String(!showing));
      btn.textContent = showing ? 'Show' : 'Hide';
    });
  });

  $('#logout-btn').addEventListener('click', async () => {
    await fetch('/cgi-bin/api?action=logout', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'X-CSRF-Token': state.csrf },
    });
    state.csrf = '';
    showLogin();
  });

  $('#theme-btn').addEventListener('click', () => {
    const cur = document.documentElement.getAttribute('data-theme');
    const next = cur === 'dark' ? 'light' : cur === 'light' ? '' : 'dark';
    if (next) document.documentElement.setAttribute('data-theme', next);
    else document.documentElement.removeAttribute('data-theme');
    toast(`Theme: ${next || 'System'}`);
  });

  $('#nav-toggle').addEventListener('click', () => {
    const open = $('#sidebar').classList.toggle('open');
    $('#nav-toggle').setAttribute('aria-expanded', String(open));
  });

  $$('.nav-item').forEach((b) => b.addEventListener('click', () => switchView(b.dataset.view)));
  $('#btn-refresh-status').addEventListener('click', () => loadStatus().catch((e) => toast(e.message)));

  // Files actions
  $('#btn-files-up').addEventListener('click', () => {
    if (!state.filesPath) return;
    const parts = state.filesPath.split('/').filter(Boolean);
    parts.pop();
    loadFiles(parts.join('/'));
  });

  $('#btn-files-mkdir').addEventListener('click', async () => {
    if (!state.filesPath) { toast('Open a share folder first.'); return; }
    const name = window.prompt('New folder name:');
    if (!name) return;
    await apiPost('files_mkdir', { path: state.filesPath, name });
    toast(`Created folder ${name}`);
    loadFiles(state.filesPath);
  });

  $('#inp-file-upload').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    e.target.value = '';
    if (!file) return;
    if (!state.filesPath) { toast('Open a share folder before uploading.'); return; }
    toast(`Uploading ${file.name}...`);
    const url = `/cgi-bin/api?action=files_upload&path=${encodeURIComponent(state.filesPath)}&filename=${encodeURIComponent(file.name)}`;
    const res = await fetch(url, {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'X-CSRF-Token': state.csrf },
      body: file,
    });
    const data = await res.json();
    if (!data.ok) { toast(data.error || 'Upload failed'); return; }
    toast(`Uploaded ${file.name}`);
    loadFiles(state.filesPath);
  });

  // Media filter
  $$('.media-filter').forEach((b) => b.addEventListener('click', () => loadMedia(b.dataset.cat)));

  // Downloads
  $('#form-dl-add').addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    await apiPost('downloads_add', Object.fromEntries(fd));
    e.currentTarget.reset();
    toast('Download started in background');
    loadDownloads();
  });
  $('#btn-dl-refresh').addEventListener('click', () => loadDownloads());
  $('#btn-dl-clear').addEventListener('click', async () => {
    await apiPost('downloads_clear');
    loadDownloads();
  });

  // Users & SSH
  $('#form-user-add').addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    await apiPost('users_add', Object.fromEntries(fd));
    e.currentTarget.reset();
    toast('NAS user created');
    loadUsers();
  });
  $('#form-admin-pw').addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    await apiPost('admin_password', Object.fromEntries(fd));
    e.currentTarget.reset();
    const banner = $('#default-pw-banner');
    if (banner) banner.hidden = true;
    toast('Password updated and saved to flash');
  });
  $('#form-ssh-keys').addEventListener('submit', async (e) => {
    e.preventDefault();
    await apiPost('ssh_keys_save', { keys: $('#txt-ssh-keys').value });
    toast('SSH authorized keys saved');
  });

  // Shares
  $('#form-share-add').addEventListener('submit', async (e) => {
    e.preventDefault();
    const fd = new FormData(e.currentTarget);
    const obj = Object.fromEntries(fd);
    obj.guest = $('#sh-guest').checked ? '1' : '0';
    await apiPost('shares_save', obj);
    e.currentTarget.reset();
    $('#sh-guest').checked = true;
    toast('Share saved and SMB reloaded');
    loadShares();
  });

  // Disks & RAID
  $('#btn-disks-refresh').addEventListener('click', () => loadDisks());
  $('#form-disk-mode').addEventListener('submit', async (e) => {
    e.preventDefault();
    const mode = new FormData(e.currentTarget).get('mode');
    const ok = await confirmModal('Format Internal Drives', `Applying volume mode "${mode}" will ERASE ALL DATA on internal SATA drives. Continue?`, 'Format Drives');
    if (!ok) return;
    toast('Configuring & formatting disks (this may take a moment)...');
    await apiPost('disks_set_mode', { mode });
    toast('Disk configuration complete');
    loadDisks();
  });
  $('#form-disk-power').addEventListener('submit', async (e) => {
    e.preventDefault();
    await apiPost('disks_util', {
      op: 'save_power',
      standby_minutes: $('#dp-standby').value,
      disk_full_threshold: $('#dp-thresh').value,
      fan_smart: $('#dp-fansmart').checked ? '1' : '0',
    });
    toast('Power & fan settings saved');
  });
  $('#btn-fan-on').addEventListener('click', async () => { await apiPost('disks_util', { op: 'fan_on' }); toast('Fan ON'); });
  $('#btn-fan-off').addEventListener('click', async () => { await apiPost('disks_util', { op: 'fan_off' }); toast('Fan OFF'); });
  $$('[data-usb-eject]').forEach((b) => b.addEventListener('click', async () => {
    await apiPost('disks_util', { op: 'usb_eject', slot: b.dataset.usbEject });
    toast(`USB Port ${b.dataset.usbEject} safely ejected`);
  }));
  $$('[data-usb-fmt]').forEach((b) => b.addEventListener('click', async () => {
    const [slot, fstype] = b.dataset.usbFmt.split(':');
    if (!(await confirmModal('Format USB Drive', `Erase all data on USB Port ${slot} and format as ${fstype.toUpperCase()}?`, 'Format USB'))) return;
    await apiPost('disks_util', { op: 'usb_format', slot, fstype });
    toast(`USB Port ${slot} formatted as ${fstype}`);
  }));

  // Backups
  $('#btn-onetouch').addEventListener('click', async () => {
    await apiPost('backups_run', { id: 'onetouch' });
    toast('One-Touch USB Copy started');
  });
  $('#form-bkp-add').addEventListener('submit', async (e) => {
    e.preventDefault();
    await apiPost('backups_save', Object.fromEntries(new FormData(e.currentTarget)));
    e.currentTarget.reset();
    toast('Scheduled backup job saved');
    loadBackups();
  });

  // System Settings
  $('#form-settings').addEventListener('submit', async (e) => {
    e.preventDefault();
    const form = e.currentTarget;
    const payload = {};
    for (const el of form.elements) {
      if (!el.name) continue;
      if (el.type === 'checkbox') payload[el.name] = el.checked ? '1' : '0';
      else payload[el.name] = el.value;
    }
    await apiPost('settings_save', payload);
    toast('Settings saved to flash; reloading services...');
  });
  $('#btn-ntp-sync').addEventListener('click', async () => {
    const r = await apiPost('ntp_sync');
    toast(`Clock synced: ${r.date}`);
  });
  $('#btn-ddns-now').addEventListener('click', async () => {
    const r = await apiPost('ddns_update');
    toast(`DDNS: ${r.status}`);
  });
  $('#btn-smtp-test').addEventListener('click', async () => {
    await apiPost('smtp_test');
    toast('Test email sent successfully');
  });

  // Firmware, Config, Power & Logs
  $('#form-fw-upload').addEventListener('submit', async (e) => {
    e.preventDefault();
    const file = $('#inp-fw-file').files[0];
    if (!file) return;
    if (file.size !== 8388608) {
      toast(`Invalid firmware size (${file.size} bytes; expected 8,388,608 bytes).`);
      return;
    }
    if (!(await confirmModal('Flash Firmware', `Verify and flash "${file.name}" to internal NOR flash? Do not power off during flashing.`, 'Flash Now'))) return;
    const prog = $('#prog-fw');
    prog.hidden = false;
    prog.removeAttribute('value');
    toast('Uploading & verifying firmware...');
    try {
      const res = await fetch('/cgi-bin/api?action=firmware_upgrade', {
        method: 'POST',
        credentials: 'same-origin',
        headers: { 'X-CSRF-Token': state.csrf },
        body: file,
      });
      const data = await res.json();
      prog.hidden = true;
      if (!data.ok) { toast(data.error || 'Firmware upgrade rejected'); return; }
      toast(data.message || 'Firmware flashed! Rebooting...');
    } catch {
      prog.hidden = true;
      toast('Upload interrupted');
    }
  });

  $('#inp-cfg-restore').addEventListener('change', async (e) => {
    const file = e.target.files[0];
    e.target.value = '';
    if (!file) return;
    if (!(await confirmModal('Restore Configuration', `Restore settings from "${file.name}" and reboot?`, 'Restore'))) return;
    const res = await fetch('/cgi-bin/api?action=cfg_restore', {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'X-CSRF-Token': state.csrf },
      body: file,
    });
    const data = await res.json();
    toast(data.ok ? data.message : (data.error || 'Restore failed'));
  });

  $('#btn-factory-reset').addEventListener('click', async () => {
    if (!(await confirmModal('Factory Reset', 'Reset all NAS200 settings, users, and shares to factory defaults (admin/nas200) and reboot?', 'Factory Reset'))) return;
    await apiPost('factory_reset');
    toast('Factory reset initiated; rebooting...');
  });

  $('#btn-reboot').addEventListener('click', async () => {
    if (!(await confirmModal('Reboot NAS200', 'Restart the NAS200 now?', 'Reboot'))) return;
    await apiPost('reboot');
    toast('Rebooting NAS200...');
  });

  $('#btn-poweroff').addEventListener('click', async () => {
    if (!(await confirmModal('Power Off NAS200', 'Safely unmount drives and power off the NAS200?', 'Power Off'))) return;
    await apiPost('poweroff');
    toast('Powering off NAS200...');
  });

  $('#btn-logs-refresh').addEventListener('click', () => loadLogs());
  const gotoPw = $('#btn-goto-password');
  if (gotoPw) gotoPw.addEventListener('click', () => switchView('users'));

  initAuth();
})();
