const esc = value => String(value ?? '').replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[char]));

const PERIOD_CONFIG = {
  daily: { label: 'Daily (Last 14 days)', unit: 'day', count: 14 },
  weekly: { label: 'Weekly (Last 12 weeks)', unit: 'week', count: 12 },
  monthly: { label: 'Monthly (Last 12 months)', unit: 'month', count: 12 },
  yearly: { label: 'Yearly (Last 5 years)', unit: 'year', count: 5 },
};

const chartInstances = new Map();
let activePeriod = 'monthly';
let lastContext = null;

function destroyCharts() {
  for (const chart of chartInstances.values()) {
    try { chart.destroy(); } catch (_) {}
  }
  chartInstances.clear();
}

function cssVar(name, fallback) {
  const value = getComputedStyle(document.documentElement).getPropertyValue(name).trim();
  return value || fallback;
}

function startOfDay(date) {
  const d = new Date(date);
  d.setHours(0, 0, 0, 0);
  return d;
}

function startOfWeek(date) {
  const d = startOfDay(date);
  const day = d.getDay();
  const diff = (day === 0 ? -6 : 1) - day;
  d.setDate(d.getDate() + diff);
  return d;
}

function startOfMonth(date) {
  const d = new Date(date);
  return new Date(d.getFullYear(), d.getMonth(), 1);
}

function startOfYear(date) {
  return new Date(new Date(date).getFullYear(), 0, 1);
}

function shiftBucket(date, unit, delta) {
  const d = new Date(date);
  if (unit === 'day') d.setDate(d.getDate() + delta);
  else if (unit === 'week') d.setDate(d.getDate() + delta * 7);
  else if (unit === 'month') d.setMonth(d.getMonth() + delta);
  else if (unit === 'year') d.setFullYear(d.getFullYear() + delta);
  return d;
}

function formatBucketLabel(date, unit) {
  if (unit === 'day') return date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' });
  if (unit === 'week') return `Wk ${date.toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}`;
  if (unit === 'month') return date.toLocaleDateString(undefined, { month: 'short', year: '2-digit' });
  return String(date.getFullYear());
}

function bucketKey(date, unit) {
  const d = unit === 'day' ? startOfDay(date)
    : unit === 'week' ? startOfWeek(date)
    : unit === 'month' ? startOfMonth(date)
    : startOfYear(date);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
}

function buildBuckets(periodKey) {
  const cfg = PERIOD_CONFIG[periodKey] || PERIOD_CONFIG.monthly;
  const now = new Date();
  const anchor = cfg.unit === 'day' ? startOfDay(now)
    : cfg.unit === 'week' ? startOfWeek(now)
    : cfg.unit === 'month' ? startOfMonth(now)
    : startOfYear(now);

  const currentBuckets = [];
  const previousBuckets = [];
  for (let i = cfg.count - 1; i >= 0; i -= 1) {
    const start = shiftBucket(anchor, cfg.unit, -i);
    currentBuckets.push({ key: bucketKey(start, cfg.unit), label: formatBucketLabel(start, cfg.unit), start });
  }
  for (let i = cfg.count * 2 - 1; i >= cfg.count; i -= 1) {
    const start = shiftBucket(anchor, cfg.unit, -i);
    previousBuckets.push({ key: bucketKey(start, cfg.unit), label: formatBucketLabel(start, cfg.unit), start });
  }
  const rangeStart = currentBuckets[0].start;
  const prevStart = previousBuckets[0].start;
  const rangeEnd = shiftBucket(anchor, cfg.unit, 1);
  return { cfg, currentBuckets, previousBuckets, rangeStart, prevStart, rangeEnd };
}

function normalizeEvents({ profiles, reports, auditLogs }) {
  const deniedAccounts = [];
  const seenAccountIds = new Set();

  for (const log of auditLogs || []) {
    if (log.target_type === 'profile' && ['deny_user', 'suspend_user', 'soft_delete_user'].includes(log.action)) {
      deniedAccounts.push({
        id: log.target_id,
        label: log.target_label || log.target_id,
        reason: log.reason || log.action.replaceAll('_', ' '),
        action: log.action,
        at: new Date(log.created_at),
      });
      seenAccountIds.add(String(log.target_id));
    }
  }

  for (const user of profiles || []) {
    const isDenied = user.account_status === 'denied' || user.account_status === 'suspended' || Boolean(user.deleted_at);
    if (!isDenied) continue;
    if (seenAccountIds.has(String(user.id))) continue;
    deniedAccounts.push({
      id: user.id,
      label: user.email || user.full_name || 'User account',
      reason: user.delete_reason || user.status_reason || (user.account_status === 'suspended' ? 'Suspended' : 'Account denied'),
      action: user.deleted_at ? 'soft_delete_user' : user.account_status === 'suspended' ? 'suspend_user' : 'deny_user',
      at: new Date(user.deleted_at || user.status_updated_at || user.created_at),
    });
  }

  const deniedReports = [];
  const seenReportIds = new Set();

  for (const log of auditLogs || []) {
    if (log.target_type === 'report' && ['reject_report', 'remove_report'].includes(log.action)) {
      const matched = (reports || []).find(r => String(r.id) === String(log.target_id));
      deniedReports.push({
        id: log.target_id,
        label: log.target_label || matched?.item_name || `Report #${log.target_id}`,
        category: matched?.category || 'Others',
        reason: log.reason || (log.action === 'remove_report' ? 'Removed by administrator' : 'Rejected report'),
        action: log.action,
        at: new Date(log.created_at),
      });
      seenReportIds.add(String(log.target_id));
    }
  }

  for (const report of reports || []) {
    const isDenied = report.status === 'rejected' || Boolean(report.deleted_at);
    if (!isDenied) continue;
    if (seenReportIds.has(String(report.id))) continue;
    deniedReports.push({
      id: report.id,
      label: report.item_name || `Report #${report.id}`,
      category: report.category || 'Others',
      reason: report.delete_reason || report.review_note || (report.deleted_at ? 'Removed by administrator' : 'Rejected report'),
      action: report.deleted_at ? 'remove_report' : 'reject_report',
      at: new Date(report.deleted_at || report.reviewed_at || report.created_at),
    });
  }

  return { deniedAccounts, deniedReports };
}

function calcTrend(current, previous) {
  if (previous === 0 && current === 0) return { pct: 0, text: '0% vs prev', state: 'flat' };
  if (previous === 0 && current > 0) return { pct: 100, text: '+100% vs prev', state: 'spike' };
  const pct = Math.round(((current - previous) / previous) * 100);
  if (pct > 0) return { pct, text: `+${pct}% vs prev`, state: 'spike' };
  if (pct < 0) return { pct, text: `${pct}% vs prev`, state: 'drop' };
  return { pct: 0, text: '0% vs prev', state: 'flat' };
}

function computeAnalytics(data, periodKey) {
  const { cfg, currentBuckets, previousBuckets, rangeStart, prevStart, rangeEnd } = buildBuckets(periodKey);
  const { deniedAccounts, deniedReports } = normalizeEvents(data);

  const curAccountCounts = new Map(currentBuckets.map(b => [b.key, 0]));
  const curReportCounts = new Map(currentBuckets.map(b => [b.key, 0]));
  const prevAccountKeys = new Set(previousBuckets.map(b => b.key));
  const prevReportKeys = new Set(previousBuckets.map(b => b.key));

  const curAccountsList = [];
  const curReportsList = [];
  let prevAccountsTotal = 0;
  let prevReportsTotal = 0;

  for (const ev of deniedAccounts) {
    if (Number.isNaN(ev.at.getTime())) continue;
    const key = bucketKey(ev.at, cfg.unit);
    if (curAccountCounts.has(key)) {
      curAccountCounts.set(key, curAccountCounts.get(key) + 1);
      curAccountsList.push(ev);
    } else if (prevAccountKeys.has(key)) {
      prevAccountsTotal += 1;
    }
  }

  for (const ev of deniedReports) {
    if (Number.isNaN(ev.at.getTime())) continue;
    const key = bucketKey(ev.at, cfg.unit);
    if (curReportCounts.has(key)) {
      curReportCounts.set(key, curReportCounts.get(key) + 1);
      curReportsList.push(ev);
    } else if (prevReportKeys.has(key)) {
      prevReportsTotal += 1;
    }
  }

  const curAccountsTotal = curAccountsList.length;
  const curReportsTotal = curReportsList.length;
  const curCombined = curAccountsTotal + curReportsTotal;
  const prevCombined = prevAccountsTotal + prevReportsTotal;

  // Trend series: Total Reports vs Items Claimed over selected buckets
  const totalReportSeriesMap = new Map(currentBuckets.map(b => [b.key, 0]));
  const claimedItemSeriesMap = new Map(currentBuckets.map(b => [b.key, 0]));

  const allReports = data.reports || [];
  const reportsInPeriod = allReports.filter(r => {
    const d = new Date(r.created_at);
    return !Number.isNaN(d.getTime()) && d >= rangeStart && d < rangeEnd;
  });

  for (const report of allReports) {
    const created = new Date(report.created_at);
    if (!Number.isNaN(created.getTime())) {
      const k = bucketKey(created, cfg.unit);
      if (totalReportSeriesMap.has(k)) {
        totalReportSeriesMap.set(k, totalReportSeriesMap.get(k) + 1);
      }
    }
    if (!report.deleted_at && report.status === 'claimed') {
      const claimedAt = new Date(report.reviewed_at || report.created_at);
      if (!Number.isNaN(claimedAt.getTime())) {
        const ck = bucketKey(claimedAt, cfg.unit);
        if (claimedItemSeriesMap.has(ck)) {
          claimedItemSeriesMap.set(ck, claimedItemSeriesMap.get(ck) + 1);
        }
      }
    }
  }

  const categoryMap = new Map();
  for (const report of reportsInPeriod) {
    const cat = String(report.category || 'Others').trim() || 'Others';
    categoryMap.set(cat, (categoryMap.get(cat) || 0) + 1);
  }
  const categoryEntries = [...categoryMap.entries()].sort((a, b) => b[1] - a[1]);

  // Separate Action & Approval Metrics
  const totalReportsCount = reportsInPeriod.length;
  const allTimeReportsCount = allReports.length;
  const reportsApprovedCount = reportsInPeriod.filter(r => !r.deleted_at && ['unclaimed', 'claimed'].includes(r.status)).length;
  const revalidationsToReviewCount = (data.reviewQueue || []).filter(r => (r.revalidation_count || 0) > 0).length;
  const reportsAwaitingApprovalCount = (data.reviewQueue || []).length;

  const activeProfiles = (data.profiles || []).filter(p => !p.deleted_at);
  const approvedUsersCount = activeProfiles.filter(p => p.account_status === 'approved').length;
  const pendingUsersCount = activeProfiles.filter(p => p.account_status === 'pending').length;
  const pendingBacklog = pendingUsersCount + reportsAwaitingApprovalCount;

  const actionBreakdown = [
    { label: 'Reports Submitted', value: totalReportsCount },
    { label: 'Reports Approved', value: reportsApprovedCount },
    { label: 'Reports Awaiting Approval', value: reportsAwaitingApprovalCount },
    { label: 'Revalidations to Review', value: revalidationsToReviewCount },
    { label: 'Approved Users', value: approvedUsersCount },
    { label: 'Total Removals', value: curCombined },
  ];

  return {
    periodKey,
    periodLabel: cfg.label,
    rangeLabel: `${rangeStart.toLocaleDateString()} – ${new Date(rangeEnd.getTime() - 1).toLocaleDateString()}`,
    prevRangeLabel: `${prevStart.toLocaleDateString()} – ${new Date(rangeStart.getTime() - 1).toLocaleDateString()}`,
    labels: currentBuckets.map(b => b.label),
    totalReportSeries: currentBuckets.map(b => totalReportSeriesMap.get(b.key) || 0),
    claimedItemSeries: currentBuckets.map(b => claimedItemSeriesMap.get(b.key) || 0),
    accountSeries: currentBuckets.map(b => curAccountCounts.get(b.key) || 0),
    reportSeries: currentBuckets.map(b => curReportCounts.get(b.key) || 0),
    curAccountsTotal,
    prevAccountsTotal,
    accountsTrend: calcTrend(curAccountsTotal, prevAccountsTotal),
    curReportsTotal,
    prevReportsTotal,
    reportsTrend: calcTrend(curReportsTotal, prevReportsTotal),
    curCombined,
    prevCombined,
    combinedTrend: calcTrend(curCombined, prevCombined),
    pendingBacklog,
    totalReportsCount,
    allTimeReportsCount,
    reportsApprovedCount,
    revalidationsToReviewCount,
    reportsAwaitingApprovalCount,
    approvedUsersCount,
    pendingUsersCount,
    curAccountsList,
    curReportsList,
    categoryEntries,
    actionBreakdown,
  };
}

const canvasBgPlugin = {
  id: 'customCanvasBackgroundColor',
  beforeDraw(chart, _args, options) {
    const { ctx } = chart;
    ctx.save();
    ctx.globalCompositeOperation = 'destination-over';
    ctx.fillStyle = options.color || '#ffffff';
    ctx.fillRect(0, 0, chart.width, chart.height);
    ctx.restore();
  },
};

function renderCharts(stats) {
  destroyCharts();
  if (!window.Chart) {
    ['chart-trend', 'chart-compare', 'chart-category', 'chart-actions'].forEach(id => {
      const canvas = document.getElementById(id);
      if (canvas?.parentElement) {
        canvas.parentElement.innerHTML = '<div class="admin-empty">Chart library failed to load. Check your network connection and click Refresh.</div>';
      }
    });
    return;
  }

  const textColor = cssVar('--text-secondary', '#475569');
  const gridColor = cssVar('--border', '#e2e8f0');
  const surfaceColor = cssVar('--surface', '#ffffff');
  const danger = cssVar('--danger', '#dc2626');
  const warning = cssVar('--warning', '#d97706');
  const accent = cssVar('--accent', '#1d4ed8');
  const success = cssVar('--success', '#059669');

  const trendCtx = document.getElementById('chart-trend')?.getContext('2d');
  if (trendCtx) {
    chartInstances.set('trend', new window.Chart(trendCtx, {
      type: 'line',
      data: {
        labels: stats.labels,
        datasets: [
          {
            label: 'Total Reports',
            data: stats.totalReportSeries,
            borderColor: accent,
            backgroundColor: 'rgba(29, 78, 216, 0.12)',
            borderWidth: 2.5,
            tension: 0.3,
            fill: true,
            pointRadius: 3.5,
          },
          {
            label: 'Items Claimed',
            data: stats.claimedItemSeries,
            borderColor: success,
            backgroundColor: 'rgba(5, 150, 105, 0.12)',
            borderWidth: 2.5,
            tension: 0.3,
            fill: true,
            pointRadius: 3.5,
          },
        ],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          customCanvasBackgroundColor: { color: surfaceColor },
          legend: { labels: { color: textColor, boxWidth: 12 } },
        },
        scales: {
          x: { ticks: { color: textColor }, grid: { color: gridColor } },
          y: { beginAtZero: true, ticks: { precision: 0, color: textColor }, grid: { color: gridColor } },
        },
      },
      plugins: [canvasBgPlugin],
    }));
  }

  const compareCtx = document.getElementById('chart-compare')?.getContext('2d');
  if (compareCtx) {
    chartInstances.set('compare', new window.Chart(compareCtx, {
      type: 'bar',
      data: {
        labels: ['Removed Accounts', 'Removed Reports', 'Total Removals'],
        datasets: [
          {
            label: 'Previous Period',
            data: [stats.prevAccountsTotal, stats.prevReportsTotal, stats.prevCombined],
            backgroundColor: 'rgba(100, 116, 139, 0.45)',
            borderRadius: 6,
          },
          {
            label: 'Selected Period',
            data: [stats.curAccountsTotal, stats.curReportsTotal, stats.curCombined],
            backgroundColor: [danger, warning, accent],
            borderRadius: 6,
          },
        ],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          customCanvasBackgroundColor: { color: surfaceColor },
          legend: { labels: { color: textColor, boxWidth: 12 } },
        },
        scales: {
          x: { ticks: { color: textColor }, grid: { display: false } },
          y: { beginAtZero: true, ticks: { precision: 0, color: textColor }, grid: { color: gridColor } },
        },
      },
      plugins: [canvasBgPlugin],
    }));
  }

  const categoryCtx = document.getElementById('chart-category')?.getContext('2d');
  if (categoryCtx) {
    const hasCats = stats.categoryEntries.length > 0;
    const labels = hasCats ? stats.categoryEntries.map(([k]) => k) : ['No reports in selected range'];
    const values = hasCats ? stats.categoryEntries.map(([, v]) => v) : [1];
    const palette = hasCats
      ? [accent, success, warning, '#7c3aed', '#0891b2', danger, '#db2777', '#65a30d']
      : [gridColor];

    chartInstances.set('category', new window.Chart(categoryCtx, {
      type: 'doughnut',
      data: {
        labels,
        datasets: [{ data: values, backgroundColor: palette, borderColor: surfaceColor, borderWidth: 2 }],
      },
      options: {
        responsive: true,
        maintainAspectRatio: false,
        cutout: '58%',
        plugins: {
          customCanvasBackgroundColor: { color: surfaceColor },
          legend: { position: 'bottom', labels: { color: textColor, boxWidth: 12, padding: 12 } },
          tooltip: { enabled: hasCats },
        },
      },
      plugins: [canvasBgPlugin],
    }));
  }

  const actionsCtx = document.getElementById('chart-actions')?.getContext('2d');
  if (actionsCtx) {
    chartInstances.set('actions', new window.Chart(actionsCtx, {
      type: 'bar',
      data: {
        labels: stats.actionBreakdown.map(item => item.label),
        datasets: [{
          label: 'Count',
          data: stats.actionBreakdown.map(item => item.value),
          backgroundColor: [accent, success, warning, '#7c3aed', '#0891b2', danger],
          borderRadius: 6,
        }],
      },
      options: {
        indexAxis: 'y',
        responsive: true,
        maintainAspectRatio: false,
        plugins: {
          customCanvasBackgroundColor: { color: surfaceColor },
          legend: { display: false },
        },
        scales: {
          x: { beginAtZero: true, ticks: { precision: 0, color: textColor }, grid: { color: gridColor } },
          y: { ticks: { color: textColor }, grid: { display: false } },
        },
      },
      plugins: [canvasBgPlugin],
    }));
  }
}

function getChartSnapshots() {
  const snapshots = {};
  for (const [key, chart] of chartInstances.entries()) {
    try {
      snapshots[key] = chart.toBase64Image('image/png', 1);
    } catch (_) {}
  }
  return snapshots;
}

async function exportAnalyticsPdf(stats, toast) {
  if (!window.jspdf?.jsPDF) {
    toast('PDF library is still loading or unavailable.', true);
    return;
  }
  const { jsPDF } = window.jspdf;
  const doc = new jsPDF({ orientation: 'portrait', unit: 'pt', format: 'a4' });
  const pageWidth = doc.internal.pageSize.getWidth();
  const snapshots = getChartSnapshots();
  let y = 42;

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(17);
  doc.text('CommNEUcate — Administrator Reports & Analytics', 40, y);
  y += 18;
  doc.setFont('helvetica', 'normal');
  doc.setFontSize(10);
  doc.setTextColor(90, 100, 115);
  doc.text(`Period: ${stats.periodLabel}  |  Range: ${stats.rangeLabel}  |  Generated: ${new Date().toLocaleString()}`, 40, y);
  doc.setTextColor(15, 23, 42);
  y += 22;

  doc.setFont('helvetica', 'bold');
  doc.setFontSize(11.5);
  doc.text('Key Metrics', 40, y);
  y += 15;
  doc.setFont('helvetica', 'normal');
  doc.setFontSize(10);
  const summaryLines = [
    `• Total Reports Submitted: ${stats.totalReportsCount} (All-time: ${stats.allTimeReportsCount})`,
    `• Reports Approved: ${stats.reportsApprovedCount}  |  Awaiting Approval: ${stats.reportsAwaitingApprovalCount}  |  Revalidations: ${stats.revalidationsToReviewCount}`,
    `• Approved Users: ${stats.approvedUsersCount}  |  Pending Users: ${stats.pendingUsersCount}`,
    `• Removed Accounts: ${stats.curAccountsTotal} (Prev: ${stats.prevAccountsTotal}, ${stats.accountsTrend.text})`,
    `• Removed Reports: ${stats.curReportsTotal} (Prev: ${stats.prevReportsTotal}, ${stats.reportsTrend.text})`,
    `• Total Removals: ${stats.curCombined} (Prev: ${stats.prevCombined}, ${stats.combinedTrend.text})`,
  ];
  for (const line of summaryLines) {
    doc.text(line, 44, y);
    y += 14;
  }

  y += 8;
  if (snapshots.trend) {
    doc.setFont('helvetica', 'bold');
    doc.text('Total Reports & Items Claimed Over Time', 40, y);
    y += 8;
    doc.addImage(snapshots.trend, 'PNG', 40, y, pageWidth - 80, 175);
    y += 192;
  }

  const halfWidth = (pageWidth - 96) / 2;
  if (snapshots.compare || snapshots.category) {
    if (y > 590) { doc.addPage(); y = 42; }
    doc.setFont('helvetica', 'bold');
    if (snapshots.compare) {
      doc.text('Period-over-Period Comparison', 40, y);
      doc.addImage(snapshots.compare, 'PNG', 40, y + 8, halfWidth, 165);
    }
    if (snapshots.category) {
      doc.text('Reports by Category', 40 + halfWidth + 16, y);
      doc.addImage(snapshots.category, 'PNG', 40 + halfWidth + 16, y + 8, halfWidth, 165);
    }
    y += 190;
  }

  if (snapshots.actions) {
    if (y > 590) { doc.addPage(); y = 42; }
    doc.setFont('helvetica', 'bold');
    doc.text('Actions & Approvals Breakdown', 40, y);
    y += 8;
    doc.addImage(snapshots.actions, 'PNG', 40, y, pageWidth - 80, 175);
  }

  doc.save(`communeucate-reports-${stats.periodKey}-${new Date().toISOString().slice(0, 10)}.pdf`);
  toast('Reports PDF exported.');
}

async function exportAnalyticsExcel(stats, auditLogs, toast) {
  if (!window.ExcelJS) {
    toast('Excel library is still loading or unavailable.', true);
    return;
  }
  const workbook = new window.ExcelJS.Workbook();
  workbook.creator = 'CommNEUcate Administrator';
  workbook.created = new Date();

  const summarySheet = workbook.addWorksheet('Summary & Charts');
  summarySheet.columns = [{ width: 34 }, { width: 22 }, { width: 22 }, { width: 22 }];
  summarySheet.addRow(['CommNEUcate Administrator Reports & Analytics']).font = { bold: true, size: 14 };
  summarySheet.addRow([`Period: ${stats.periodLabel}`, `Range: ${stats.rangeLabel}`, `Generated: ${new Date().toLocaleString()}`]);
  summarySheet.addRow([]);
  summarySheet.addRow(['Metric', 'Selected Period', 'Previous Period / Context', '% Change']).font = { bold: true };
  summarySheet.addRow(['Total Reports Submitted', stats.totalReportsCount, `All-time: ${stats.allTimeReportsCount}`, '-']);
  summarySheet.addRow(['Reports Approved', stats.reportsApprovedCount, `Awaiting: ${stats.reportsAwaitingApprovalCount}`, '-']);
  summarySheet.addRow(['Revalidations to Review', stats.revalidationsToReviewCount, 'Active queue', '-']);
  summarySheet.addRow(['Approved Users', stats.approvedUsersCount, `Pending: ${stats.pendingUsersCount}`, '-']);
  summarySheet.addRow(['Removed Accounts', stats.curAccountsTotal, stats.prevAccountsTotal, stats.accountsTrend.text]);
  summarySheet.addRow(['Removed Reports', stats.curReportsTotal, stats.prevReportsTotal, stats.reportsTrend.text]);
  summarySheet.addRow(['Total Removals', stats.curCombined, stats.prevCombined, stats.combinedTrend.text]);
  summarySheet.addRow([]);

  summarySheet.addRow(['Reports by Category', 'Count']).font = { bold: true };
  for (const [cat, count] of stats.categoryEntries) {
    summarySheet.addRow([cat, count]);
  }

  const snapshots = getChartSnapshots();
  let imageRow = summarySheet.rowCount + 2;
  for (const [label, key] of [
    ['Total Reports & Items Claimed Trend', 'trend'],
    ['Period Comparison', 'compare'],
    ['Reports by Category', 'category'],
    ['Actions & Approvals Breakdown', 'actions'],
  ]) {
    if (!snapshots[key]) continue;
    summarySheet.getCell(`A${imageRow}`).value = label;
    summarySheet.getCell(`A${imageRow}`).font = { bold: true };
    const imageId = workbook.addImage({ base64: snapshots[key], extension: 'png' });
    summarySheet.addImage(imageId, { tl: { col: 0, row: imageRow }, ext: { width: 560, height: 260 } });
    imageRow += 16;
  }

  const accountsSheet = workbook.addWorksheet('Removed Accounts');
  accountsSheet.columns = [{ width: 28 }, { width: 18 }, { width: 42 }, { width: 24 }];
  accountsSheet.addRow(['Account', 'Action', 'Reason', 'Date']).font = { bold: true };
  for (const ev of stats.curAccountsList) {
    accountsSheet.addRow([ev.label, ev.action, ev.reason, ev.at.toLocaleString()]);
  }

  const reportsSheet = workbook.addWorksheet('Removed Reports');
  reportsSheet.columns = [{ width: 26 }, { width: 18 }, { width: 18 }, { width: 42 }, { width: 24 }];
  reportsSheet.addRow(['Item', 'Category', 'Action', 'Reason', 'Date']).font = { bold: true };
  for (const ev of stats.curReportsList) {
    reportsSheet.addRow([ev.label, ev.category, ev.action, ev.reason, ev.at.toLocaleString()]);
  }

  const auditSheet = workbook.addWorksheet('Audit Logs');
  auditSheet.columns = [{ width: 24 }, { width: 18 }, { width: 26 }, { width: 42 }, { width: 24 }];
  auditSheet.addRow(['Administrator', 'Action', 'Target', 'Reason', 'Timestamp']).font = { bold: true };
  for (const log of (auditLogs || []).slice(0, 250)) {
    auditSheet.addRow([log.admin_email || log.admin_id, log.action, log.target_label || log.target_id, log.reason, new Date(log.created_at).toLocaleString()]);
  }

  const buffer = await workbook.xlsx.writeBuffer();
  const blob = new Blob([buffer], { type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' });
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = `communeucate-reports-${stats.periodKey}-${new Date().toISOString().slice(0, 10)}.xlsx`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
  toast('Reports Excel workbook exported.');
}

export function renderAnalyticsView({ container, data, toast }) {
  lastContext = { container, data, toast };
  const stats = computeAnalytics(data, activePeriod);

  const trendPill = trend => {
    const arrow = trend.state === 'spike' ? '▲' : trend.state === 'drop' ? '▼' : '●';
    return `<span class="kpi-trend ${trend.state}">${arrow} ${esc(trend.text)}</span>`;
  };

  container.innerHTML = `
    <div class="admin-page-heading">
      <div>
        <h1>Reports &amp; Analytics</h1>
        <p>${esc(stats.periodLabel)} · ${esc(stats.rangeLabel)}</p>
      </div>
      <div class="analytics-toolbar">
        <div class="period-filter" role="group" aria-label="Timeframe filter">
          ${Object.keys(PERIOD_CONFIG).map(key => `<button type="button" class="period-btn${activePeriod === key ? ' active' : ''}" data-period="${key}">${key[0].toUpperCase() + key.slice(1)}</button>`).join('')}
        </div>
        <button type="button" class="admin-secondary" id="export-pdf-btn">Export PDF</button>
        <button type="button" class="admin-primary" id="export-excel-btn">Export Excel</button>
      </div>
    </div>

    <div class="analytics-kpis">
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Removed Accounts</span>
        <strong>${stats.curAccountsTotal}</strong>
        <div class="kpi-foot">${trendPill(stats.accountsTrend)}<small>Prev: ${stats.prevAccountsTotal}</small></div>
      </article>
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Removed Reports</span>
        <strong>${stats.curReportsTotal}</strong>
        <div class="kpi-foot">${trendPill(stats.reportsTrend)}<small>Prev: ${stats.prevReportsTotal}</small></div>
      </article>
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Total Removals</span>
        <strong>${stats.curCombined}</strong>
        <div class="kpi-foot">${trendPill(stats.combinedTrend)}<small>Prev: ${stats.prevCombined}</small></div>
      </article>
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Pending Review Backlog</span>
        <strong>${stats.pendingBacklog}</strong>
        <div class="kpi-foot"><span class="kpi-trend flat">● Active queue</span><small>${stats.pendingUsersCount} users · ${stats.reportsAwaitingApprovalCount} reports</small></div>
      </article>
    </div>

    <div class="analytics-kpis">
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Total Reports Submitted</span>
        <strong>${stats.totalReportsCount}</strong>
        <div class="kpi-foot"><span class="kpi-trend flat">● Selected period</span><small>All-time: ${stats.allTimeReportsCount}</small></div>
      </article>
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Reports Approved</span>
        <strong>${stats.reportsApprovedCount}</strong>
        <div class="kpi-foot"><span class="kpi-trend drop">● Published</span><small>Awaiting: ${stats.reportsAwaitingApprovalCount}</small></div>
      </article>
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Revalidations to Review</span>
        <strong>${stats.revalidationsToReviewCount}</strong>
        <div class="kpi-foot"><span class="kpi-trend ${stats.revalidationsToReviewCount > 0 ? 'spike' : 'flat'}">● Resubmitted</span><small>In approval queue</small></div>
      </article>
      <article class="surface-card analytics-kpi">
        <span class="kpi-label">Approved Users</span>
        <strong>${stats.approvedUsersCount}</strong>
        <div class="kpi-foot"><span class="kpi-trend drop">● Active access</span><small>Pending users: ${stats.pendingUsersCount}</small></div>
      </article>
    </div>

    <div class="analytics-charts-grid">
      <article class="surface-card analytics-chart-card analytics-chart-wide">
        <div class="chart-card-head">
          <h2>Total Reports &amp; Items Claimed Over Time</h2>
          <small>${esc(stats.rangeLabel)}</small>
        </div>
        <div class="chart-canvas-wrap"><canvas id="chart-trend"></canvas></div>
      </article>
      <article class="surface-card analytics-chart-card">
        <div class="chart-card-head">
          <h2>Period-over-Period Comparison</h2>
          <small>Selected vs. previous window</small>
        </div>
        <div class="chart-canvas-wrap"><canvas id="chart-compare"></canvas></div>
      </article>
      <article class="surface-card analytics-chart-card">
        <div class="chart-card-head">
          <h2>Reports by Category</h2>
          <small>${stats.totalReportsCount} reports in range</small>
        </div>
        <div class="chart-canvas-wrap"><canvas id="chart-category"></canvas></div>
      </article>
      <article class="surface-card analytics-chart-card analytics-chart-wide">
        <div class="chart-card-head">
          <h2>Actions &amp; Approvals Breakdown</h2>
          <small>Submissions, approvals, revalidations &amp; moderation</small>
        </div>
        <div class="chart-canvas-wrap"><canvas id="chart-actions"></canvas></div>
      </article>
    </div>
  `;

  container.querySelectorAll('[data-period]').forEach(btn => {
    btn.addEventListener('click', () => {
      activePeriod = btn.dataset.period;
      renderAnalyticsView({ container, data, toast });
    });
  });
  container.querySelector('#export-pdf-btn')?.addEventListener('click', () => exportAnalyticsPdf(stats, toast));
  container.querySelector('#export-excel-btn')?.addEventListener('click', () => exportAnalyticsExcel(stats, data.auditLogs, toast));

  requestAnimationFrame(() => renderCharts(stats));
}

export function refreshAnalyticsThemeIfVisible() {
  if (!lastContext) return;
  if (document.getElementById('chart-trend')) {
    renderAnalyticsView(lastContext);
  }
}
