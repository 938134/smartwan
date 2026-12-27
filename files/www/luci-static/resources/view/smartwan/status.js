'use strict';
'require view';
'require poll';
'require uci';

/* 多 WAN 智能选路 - 一屏总览（只读 + 手动触发） */
var DATA_URL = '/cgi-bin/luci/admin/services/smartwan/data';
var APPLY_URL = '/cgi-bin/luci/admin/services/smartwan/apply';

function esc(s) {
  return String(s == null ? '' : s)
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
}

function scoreColor(score) {
  if (score >= 85) return 'var(--success)';
  if (score >= 60) return 'var(--warning)';
  return 'var(--danger)';
}

function metric(label, value, sub) {
  return '<div class="smartwan-metric"><div class="smartwan-metric-label">' + esc(label) +
    '</div><div class="smartwan-metric-value">' + esc(value) +
    '</div>' + (sub ? '<div class="smartwan-metric-sub">' + esc(sub) + '</div>' : '') + '</div>';
}

function wanCard(wan, matrix) {
  var m = (matrix && matrix[wan.name]) || {};
  var rows = Object.keys(m).map(function(cat) {
    var s = m[cat];
    var pct = Math.max(0, Math.min(100, s.score || 0));
    return '<div class="ws-row">' +
      '<span class="ws-cat">' + esc(cat) + '</span>' +
      '<span class="ws-bar"><span class="ws-bar-in" style="width:' + pct + '%;background:' + scoreColor(s.score) + '"></span></span>' +
      '<span class="ws-num">' + (s.score == null ? '--' : Math.round(s.score)) + '</span>' +
      '<span class="ws-rtt">' + (s.rtt == null ? '--' : s.rtt + 'ms') + '</span>' +
      '</div>';
  }).join('');
  return '<div class="ws-wan"><div class="ws-wan-head"><strong>' + esc(wan.name) +
    '</strong><span class="ws-iface">' + esc(wan.iface || '') + '</span></div>' +
    (rows || '<div class="ws-empty">暂无探测数据</div>') + '</div>';
}

function decisionTable(decision, wans) {
  var map = {};
  (decision || '').split('\n').forEach(function(l) {
    l = l.trim();
    if (!l) return;
    var p = l.split('\t');
    if (p.length >= 2) map[p[0]] = p[1];
  });
  var CATS = ['mobile', 'wasu', 'telecom', 'unicom', 'edu', 'guangdian', 'cloud', 'othercn'];
  var LABEL = { mobile: '移动段', wasu: '华数段', telecom: '电信段', unicom: '联通段', edu: '教育网', guangdian: '广电/铁通', cloud: '云厂商', othercn: '其他 CN' };
  var wanSet = {};
  (wans || []).forEach(function(w) { wanSet[w.name] = true; });
  var rows = CATS.map(function(c) {
    var w = map[c] || 'default';
    var color = wanSet[w] ? 'var(--success)' : 'var(--muted-foreground)';
    return '<div class="ws-drow"><span>' + esc(LABEL[c] || c) + '</span><span style="color:' + color + '">' +
      esc(w === 'default' ? '默认路由' : w) + '</span></div>';
  }).join('');
  return '<div class="ws-dtable">' + rows + '</div>';
}

function buildView(d) {
  var meta = d.meta || {};
  var sets = (meta && meta.sets) || {};
  var total = (meta && meta.total_prefixes) != null ? meta.total_prefixes : '--';
  var built = (meta && meta.built_str) ? meta.built_str : '--';
  var wans = d.wans || [];
  var matrix = (d.matrix && d.matrix.matrix) || {};
  var decCount = (d.decision || '').trim().split('\n').filter(function(l) { return l.trim(); }).length;
  var logLines = (d.log || '').split('\n').slice(-30).reverse();

  var m = '';
  m += metric('网段库前缀数', total, '8 个归属组');
  m += metric('活跃 WAN', wans.length, '自动/手动');
  m += metric('上次更新', built, '每日 ' + (meta.update_hour || 2) + ':00');
  m += metric('策略规则', decCount, '归属→线路');

  var wanCards = wans.map(function(w) { return wanCard(w, matrix); }).join('');

  var log = logLines.map(function(l) {
    return '<div class="ws-logline">' + esc(l) + '</div>';
  }).join('') || '<div class="ws-empty">暂无日志</div>';

  return '' +
    '<div class="cbi-section" style="margin-bottom:16px">' +
      '<div style="display:flex;align-items:center;justify-content:space-between;margin-bottom:10px">' +
        '<div><strong>多 WAN 智能选路</strong><div class="muted">运营商归属驱动的自动选路</div></div>' +
        '<div style="display:flex;gap:8px;align-items:center">' +
          '<span class="ws-badge">运行中</span>' +
          '<button class="cbi-button cbi-button-action" id="ws_refresh">立即刷新</button>' +
        '</div>' +
      '</div>' +
      '<div class="ws-metrics">' + m + '</div>' +
    '</div>' +
    '<div class="ws-wans">' + wanCards + '</div>' +
    '<div class="cbi-section" style="margin-top:16px">' +
      '<div class="ws-dtitle">运营商归属 → 最优线路</div>' + decisionTable(d.decision, wans) +
    '</div>' +
    '<div class="cbi-section" style="margin-top:16px">' +
      '<div class="ws-dtitle">运行日志（最近 30 行）</div>' +
      '<div class="ws-log">' + log + '</div>' +
    '</div>' +
    '<style>' +
      '.ws-metrics{display:grid;grid-template-columns:repeat(4,1fr);gap:10px}' +
      '.ws-metric{background:var(--muted);border-radius:10px;padding:12px}' +
      '.ws-metric-label{font-size:12px;color:var(--muted-foreground);margin-bottom:4px}' +
      '.ws-metric-value{font-size:22px;font-weight:500;color:var(--foreground)}' +
      '.ws-metric-sub{font-size:11px;color:var(--muted-foreground);margin-top:2px}' +
      '.ws-badge{font-size:12px;padding:4px 10px;border-radius:8px;background:var(--success);color:#fff}' +
      '.ws-wans{display:grid;grid-template-columns:repeat(auto-fit,minmax(220px,1fr));gap:12px}' +
      '.ws-wan{background:var(--card);border:0.5px solid var(--border);border-radius:12px;padding:12px}' +
      '.ws-wan-head{display:flex;justify-content:space-between;margin-bottom:8px}' +
      '.ws-iface{font-size:11px;color:var(--muted-foreground)}' +
      '.ws-row{display:grid;grid-template-columns:72px 1fr 30px 44px;gap:6px;align-items:center;font-size:12px;padding:3px 0}' +
      '.ws-cat{color:var(--muted-foreground)}' +
      '.ws-bar{height:6px;border-radius:3px;background:var(--muted);overflow:hidden}' +
      '.ws-bar-in{display:block;height:100%;border-radius:3px}' +
      '.ws-num{font-weight:500;text-align:right}' +
      '.ws-rtt{color:var(--muted-foreground);text-align:right}' +
      '.ws-empty{font-size:12px;color:var(--muted-foreground)}' +
      '.ws-dtitle{font-weight:500;margin-bottom:8px}' +
      '.ws-dtable{display:grid;grid-template-columns:repeat(4,1fr);gap:6px 16px;font-size:13px}' +
      '.ws-drow{display:flex;justify-content:space-between;padding:4px 0;border-bottom:0.5px solid var(--border)}' +
      '.ws-log{background:var(--muted);border-radius:8px;padding:10px;font-family:var(--font-mono);font-size:11px;max-height:260px;overflow:auto}' +
      '.ws-logline{white-space:pre-wrap;color:var(--muted-foreground);line-height:1.5}' +
      '.muted{font-size:12px;color:var(--muted-foreground)}' +
    '</style>';
}

return view.extend({
  load: function() {
    this.interval = 30;
  },
  render: function() {
    var self = this;
    var root = E([]);
    poll.add(function() { return self.fetchData(); }, this.interval);
    self.fetchData();
    return root;
  },
  fetchData: function() {
    var self = this;
    return fetch(DATA_URL).then(function(r) { return r.json(); }).then(function(d) {
      self.renderView(d);
    }).catch(function() {});
  },
  renderView: function(d) {
    var root = document.body;
    var host = null;
    // 在页面主容器内渲染
    var main = document.querySelector('.main .container, .main-content, #maincontent, .cbi-page');
    if (main) { host = main; }
    else {
      host = document.getElementById('smartwan_host');
      if (!host) {
        host = document.createElement('div');
        host.id = 'smartwan_host';
        document.body.appendChild(host);
      }
    }
    host.innerHTML = buildView(d);
    var btn = document.getElementById('ws_refresh');
    if (btn) btn.addEventListener('click', function() {
      fetch(APPLY_URL, { method: 'POST' }).then(function() {
        setTimeout(function() { self.fetchData(); }, 3000);
      });
    });
  }
});
