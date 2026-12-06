import { supabase } from '../backend.js';
import { openChatDialog } from '../chat-ui.js';
import { renderAnalyticsView, refreshAnalyticsThemeIfVisible } from './analytics.js';

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const esc = value => String(value ?? '').replace(/[&<>"']/g, char => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[char]));

let adminUser = null;
let currentView = 'dashboard';
let reportsTab = 'queue';
let usersTab = 'active';
let auditFilter = 'all';
let pendingRejectId = null;
let pendingConfirmAction = null;
let profilesCache = [];
let reportCache = [];
let claimsCache = [];
let secretsMap = new Map();
let auditCache = [];
let toastTimer;

function toast(message, error = false) {
  const node = $('#admin-toast');
  node.textContent = message;
  node.classList.toggle('error', error);
  node.classList.add('show');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => node.classList.remove('show'), 3300);
}

function showPortal(isAdmin) {
  $('#admin-login').classList.toggle('hidden', isAdmin);
  $('#admin-app').classList.toggle('hidden', !isAdmin);
  if (isAdmin) {
    $('#admin-email').textContent = adminUser.email || '';
    renderView(currentView);
  }
}

async function verifyAndEnter(session) {
  if (!session?.user) { adminUser = null; showPortal(false); return; }
  const { data, error } = await supabase
    .from('profiles')
    .select('role,account_status,deleted_at')
    .eq('id', session.user.id)
    .maybeSingle();
  if (error || data?.role !== 'admin' || data?.deleted_at) {
    await supabase.auth.signOut();
    $('#admin-login-message').textContent = data
      ? 'This account does not have active administrator access.'
      : 'Administrator profile not found. Ask an existing administrator to grant access.';
    showPortal(false);
    return;
  }
  adminUser = session.user;
  showPortal(true);
}

function setActiveView(view) {
  currentView = view;
  $$('.admin-nav,.admin-mobile-nav button').forEach(button => button.classList.toggle('active', button.dataset.view === view));
  $('#admin-page-title').textContent = ({
    dashboard: 'Dashboard',
    reports: 'Approvals',
    users: 'Manage users',
    analytics: 'Reports',
    audit: 'Audit log',
    messages: 'Messages',
  })[view] || 'Dashboard';
}

async function logAdminAction({ action, targetType, targetId, targetLabel, reason, metadata = {} }) {
  const cleanReason = String(reason || '').trim();
  if (!adminUser || !cleanReason) return;
  const { error } = await supabase.from('admin_audit_logs').insert({
    admin_id: adminUser.id,
    admin_email: adminUser.email || null,
    action,
    target_type: targetType,
    target_id: String(targetId),
    target_label: targetLabel ? String(targetLabel).slice(0, 140) : null,
    reason: cleanReason.slice(0, 500),
    metadata,
  });
  if (error) {
    console.warn('Audit log write failed:', error);
  }
}

function openConfirmAction({ kicker = 'CONFIRM ACTION', title, description, warning = '', confirmLabel = 'Confirm', confirmTone = 'danger', defaultReason = '', onConfirm }) {
  pendingConfirmAction = onConfirm;
  $('#action-confirm-kicker').textContent = kicker;
  $('#action-confirm-title').textContent = title;
  $('#action-confirm-desc').textContent = description;
  const warnBox = $('#action-confirm-warning');
  if (warning) {
    warnBox.textContent = warning;
    warnBox.classList.remove('hidden');
  } else {
    warnBox.textContent = '';
    warnBox.classList.add('hidden');
  }
  const submitBtn = $('#submit-action-confirm');
  submitBtn.textContent = confirmLabel;
  submitBtn.className = confirmTone === 'primary' ? 'admin-primary' : 'admin-danger';
  submitBtn.disabled = false;
  $('#action-confirm-form').reset();
  $('#action-confirm-reason').value = defaultReason;
  $('#action-confirm-dialog').showModal();
}

async function fetchAdminData() {
  const [profilesResult, reportsResult, claimsResult, secretsResult, messagesResult, auditResult] = await Promise.all([
    supabase
      .from('profiles')
      .select('id,email,full_name,role,account_status,status_reason,status_updated_at,deleted_at,deleted_by,delete_reason,created_at')
      .order('created_at', { ascending: false }),
    supabase.from('reports').select('*').order('created_at', { ascending: false }),
    supabase
      .from('claims')
      .select('id,report_id,claimer_id,security_answer,proof_image_url,status,created_at')
      .order('created_at', { ascending: false }),
    supabase.from('report_secrets').select('report_id,expected_answer'),
    supabase
      .from('messages')
      .select('id,item_id,sender_id,receiver_id,content,created_at')
      .not('item_id', 'is', null)
      .order('created_at', { ascending: false })
      .limit(500),
    supabase
      .from('admin_audit_logs')
      .select('id,admin_id,admin_email,action,target_type,target_id,target_label,reason,metadata,created_at')
      .order('created_at', { ascending: false })
      .limit(500),
  ]);
  const error = profilesResult.error || reportsResult.error || claimsResult.error || messagesResult.error;
  if (error) throw error;
  profilesCache = profilesResult.data || [];
  reportCache = reportsResult.data || [];
  claimsCache = claimsResult.data || [];
  secretsMap = new Map((secretsResult.data || []).map(s => [String(s.report_id), s.expected_answer || '']));
  auditCache = auditResult.error ? [] : (auditResult.data || []);

  const pendingClaims = claimsCache.filter(c => c.status === 'pending');
  const pendingClaimByReport = new Map();
  for (const claim of pendingClaims) {
    const key = String(claim.report_id);
    if (!pendingClaimByReport.has(key)) pendingClaimByReport.set(key, claim);
  }

  const activeReports = reportCache.filter(report => !report.deleted_at);
  const claimRequests = activeReports
    .filter(report => pendingClaimByReport.has(String(report.id)))
    .map(report => ({ report, claim: pendingClaimByReport.get(String(report.id)) }));
  const reviewQueue = activeReports.filter(
    report => report.status === 'pending_review' && !pendingClaimByReport.has(String(report.id)),
  );
  return {
    profiles: profilesCache,
    reports: reportCache,
    activeReports,
    reviewQueue,
    claimRequests,
    claims: claimsCache,
    messages: messagesResult.data || [],
    auditLogs: auditCache,
  };
}

async function renderView(view) {
  if (!adminUser) return;
  setActiveView(view);
  const content = $('#admin-content');
  content.innerHTML = '<div class="admin-empty"><span class="spinner"></span></div>';
  try {
    const data = await fetchAdminData();
    if (view === 'dashboard') renderDashboard(data);
    else if (view === 'reports') renderReports(data);
    else if (view === 'users') renderUsers(data.profiles);
    else if (view === 'analytics') {
      updateStepAnalyticsView(content, data);
    } else if (view === 'audit') renderAuditLog(data.auditLogs);
    else if (view === 'messages') renderMessages(data.messages, data.profiles, data.reports);
  } catch (error) {
    console.error('Admin data load failed:', error);
    content.innerHTML = `<div class="admin-empty">Could not load administrator data.<br /><small>${esc(error.message)}</small></div>`;
  }
}

function updateStepAnalyticsView(content, data) {
  renderAnalyticsView({ container: content, data, toast });
}

function renderDashboard({ profiles, activeReports, reviewQueue, claimRequests, reports }) {
  const activeProfiles = profiles.filter(user => !user.deleted_at);
  const pendingUsers = activeProfiles.filter(user => user.account_status === 'pending').length;
  const approvedUsers = activeProfiles.filter(user => user.account_status === 'approved').length;
  const revalidations = reviewQueue.filter(report => (report.revalidation_count || 0) > 0).length;
  const removedCount = reports.filter(report => Boolean(report.deleted_at)).length;
  const content = $('#admin-content');
  const queueCards = [
    ...claimRequests.map(entry => claimCard(entry, profiles)),
    ...reviewQueue.map(report => reportCard(report, profiles)),
  ];
  const previewCards = queueCards.length
    ? queueCards.slice(0, 4)
    : activeReports.slice(0, 4).map(report => reportCard(report, profiles));
  const headingText = queueCards.length ? 'Latest in approval & claim queue' : 'Recent active reports';

  content.innerHTML = `
    <div class="admin-page-heading">
      <div>
        <h1>Administrator Dashboard</h1>
        <p>Review submissions, approve claims, moderate reports, and manage access for the NEU community.</p>
      </div>
      <button class="admin-secondary" data-goto="analytics">Open reports</button>
    </div>
    <div class="admin-stats">
      <article class="surface-card admin-stat"><strong>${reviewQueue.length}</strong><span>Reports awaiting approval</span></article>
      <article class="surface-card admin-stat"><strong>${claimRequests.length}</strong><span>Claims awaiting review · ${revalidations} revalidations</span></article>
      <article class="surface-card admin-stat"><strong>${pendingUsers}</strong><span>Users awaiting approval</span></article>
      <article class="surface-card admin-stat"><strong>${approvedUsers}</strong><span>Approved users · ${removedCount} removed reports</span></article>
    </div>
    <div class="admin-section-head">
      <h2>${headingText}</h2>
      <button class="admin-refresh" data-goto="reports">Manage all approvals</button>
    </div>
    <div class="admin-queue-list">
      ${previewCards.length
        ? previewCards.join('')
        : '<div class="surface-card admin-empty">No active reports found.</div>'}
    </div>
  `;
  $$('[data-goto="reports"]', content).forEach(button => button.addEventListener('click', () => renderView('reports')));
  $$('[data-goto="analytics"]', content).forEach(button => button.addEventListener('click', () => renderView('analytics')));
  bindReportActions(content);
}

function reportCard(report, profiles) {
  const reporter = profiles.find(profile => profile.id === report.reporter_id);
  const revalidation = (report.revalidation_count || 0) > 0;
  const isRemoved = Boolean(report.deleted_at);
  const isPending = !isRemoved && report.status === 'pending_review';
  const isRejected = !isRemoved && report.status === 'rejected';
  const statusLabel = isRemoved ? 'Removed'
    : revalidation && isPending ? 'Revalidation'
    : report.status === 'pending_review' ? 'New report'
    : report.status === 'unclaimed' ? 'Published'
    : report.status === 'claimed' ? 'Claimed'
    : 'Rejected';
  const tagClass = isRemoved ? 'removed'
    : isRejected ? 'rejected'
    : revalidation && isPending ? 'revalidation'
    : '';

  return `<article class="surface-card admin-report-card${isRemoved ? ' is-removed' : ''}">
    ${report.image_url
      ? `<img class="admin-report-thumb" src="${esc(report.image_url)}" alt="${esc(report.item_name)}" />`
      : '<div class="admin-report-placeholder" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.086-3.086a2 2 0 0 0-2.828 0L6 21"/></svg></div>'}
    <div class="admin-report-info">
      <div class="admin-report-top">
        <span class="queue-tag${tagClass ? ` ${tagClass}` : ''}">${esc(statusLabel)}</span>
        <span class="admin-report-top-note">${esc(report.category || 'Other')}</span>
      </div>
      <h3>${esc(report.item_name)}</h3>
      <p>Reporter: ${esc(reporter?.full_name || reporter?.email || 'Unknown')} ${reporter?.email ? `· ${esc(reporter.email)}` : ''}</p>
      <p>Found at ${esc(report.location_found || 'Unknown')} · ${esc(report.date_found || '')}</p>
      <p>${esc(report.description || '')}</p>
      ${report.review_note ? `<p class="admin-report-note">Review note: ${esc(report.review_note)}</p>` : ''}
      ${report.delete_reason ? `<p class="admin-report-note is-danger">Removal reason: ${esc(report.delete_reason)}</p>` : ''}
      <div class="admin-report-actions">
        ${isPending ? `<button class="approve-button" data-approve="${esc(report.id)}">Approve and publish</button><button class="reject-button" data-reject="${esc(report.id)}">Reject with note</button>` : ''}
        ${isRejected ? `<button class="approve-button" data-resolve-report="${esc(report.id)}">Resolve &amp; publish</button>` : ''}
        ${!isRemoved ? `<button class="remove-button" data-remove-report="${esc(report.id)}">Remove report</button>` : `<button class="restore-button" data-restore-report="${esc(report.id)}">Restore report</button>`}
      </div>
    </div>
  </article>`;
}

function claimCard({ report, claim }, profiles) {
  const reporter = profiles.find(profile => profile.id === report.reporter_id);
  const claimer = profiles.find(profile => profile.id === claim.claimer_id);
  const expectedAnswer = secretsMap.get(String(report.id)) || '';
  return `<article class="surface-card admin-report-card admin-claim-card">
    ${report.image_url
      ? `<img class="admin-report-thumb" src="${esc(report.image_url)}" alt="${esc(report.item_name)}" />`
      : '<div class="admin-report-placeholder" aria-hidden="true"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.086-3.086a2 2 0 0 0-2.828 0L6 21"/></svg></div>'}
    <div class="admin-report-info">
      <div class="admin-report-top">
        <span class="queue-tag claim-tag">Claim Request</span>
        <span class="admin-report-top-note">${esc(report.category || 'Other')}</span>
      </div>
      <h3>${esc(report.item_name)}</h3>
      <p><strong>Claimer:</strong> ${esc(claimer?.full_name || claimer?.email || 'Unknown')}${claimer?.email ? ` · ${esc(claimer.email)}` : ''}</p>
      <p>Reporter: ${esc(reporter?.full_name || reporter?.email || 'Unknown')}${reporter?.email ? ` · ${esc(reporter.email)}` : ''}</p>
      <p>Found at ${esc(report.location_found || 'Unknown')} · ${esc(report.date_found || '')}</p>
      <div class="claim-verify-box">
        ${report.security_question ? `<p><strong>Security Question:</strong> ${esc(report.security_question)}</p>` : ''}
        <p><strong>Expected Answer:</strong> ${esc(expectedAnswer || 'Not set')}</p>
        <p><strong>Claimer Answer:</strong> ${esc(claim.security_answer || 'No answer provided')}</p>
        ${claim.proof_image_url ? `<div class="claim-proof-wrap" data-proof-path="${esc(claim.proof_image_url)}"><span class="claim-proof-loading">Loading proof photo…</span></div>` : '<p><strong>Proof Photo:</strong> None attached</p>'}
      </div>
      <div class="admin-report-actions">
        <button type="button" class="approve-button" data-approve-claim="${esc(claim.id)}" data-claim-report="${esc(report.id)}">Approve claim</button>
        <button type="button" class="reject-button" data-reject-claim="${esc(claim.id)}" data-claim-report="${esc(report.id)}">Reject claim</button>
        ${claim.claimer_id ? `<button type="button" class="message-reporter-button" data-msg-claimer="${esc(claim.claimer_id)}" data-msg-report="${esc(report.id)}" data-msg-title="Message ${esc(claimer?.full_name || claimer?.email || 'claimer')}">Message claimer</button>` : ''}
        <button type="button" class="remove-button" data-remove-report="${esc(report.id)}">Remove report</button>
      </div>
    </div>
  </article>`;
}

function renderReports({ reviewQueue, claimRequests, activeReports, reports, profiles }) {
  const content = $('#admin-content');
  const flaggedOrRejected = activeReports.filter(r => r.status === 'rejected' || (r.revalidation_count || 0) > 0);
  const removedReports = reports.filter(r => Boolean(r.deleted_at));

  const tabItems = {
    queue: reviewQueue,
    claims: claimRequests,
    active: activeReports,
    flagged: flaggedOrRejected,
    removed: removedReports,
  };

  content.innerHTML = `
    <div class="admin-page-heading">
      <div>
        <h1>Approvals &amp; Claims</h1>
        <p>Approve item reports, verify ownership claims, or soft-delete submitted reports.</p>
      </div>
      <input class="user-search" id="report-search" type="search" placeholder="Search item, category, or location" />
    </div>
    <div class="admin-filter-tabs" role="tablist" aria-label="Report filters">
      <button type="button" class="filter-tab${reportsTab === 'queue' ? ' active' : ''}" data-rtab="queue">Approval queue (${reviewQueue.length})</button>
      <button type="button" class="filter-tab${reportsTab === 'claims' ? ' active' : ''}" data-rtab="claims">Claim requests (${claimRequests.length})</button>
      <button type="button" class="filter-tab${reportsTab === 'active' ? ' active' : ''}" data-rtab="active">All active (${activeReports.length})</button>
      <button type="button" class="filter-tab${reportsTab === 'flagged' ? ' active' : ''}" data-rtab="flagged">Rejected / Revalidated (${flaggedOrRejected.length})</button>
      <button type="button" class="filter-tab${reportsTab === 'removed' ? ' active' : ''}" data-rtab="removed">Removed (${removedReports.length})</button>
    </div>
    <div id="admin-reports-list" class="admin-queue-list"></div>
  `;

  const paintList = () => {
    const term = ($('#report-search').value || '').trim().toLowerCase();
    const listEl = $('#admin-reports-list');
    if (reportsTab === 'claims') {
      const filteredClaims = (tabItems.claims || []).filter(({ report, claim }) => {
        if (!term) return true;
        const claimer = profiles.find(p => p.id === claim.claimer_id);
        const reporter = profiles.find(p => p.id === report.reporter_id);
        return `${report.item_name || ''} ${report.category || ''} ${claimer?.email || ''} ${claimer?.full_name || ''} ${reporter?.email || ''}`.toLowerCase().includes(term);
      });
      listEl.innerHTML = filteredClaims.length
        ? filteredClaims.map(entry => claimCard(entry, profiles)).join('')
        : '<div class="surface-card admin-empty">No pending claim requests.</div>';
      bindReportActions(listEl);
      return;
    }

    const list = (tabItems[reportsTab] || []).filter(r => {
      if (!term) return true;
      const reporter = profiles.find(p => p.id === r.reporter_id);
      return `${r.item_name || ''} ${r.category || ''} ${r.location_found || ''} ${reporter?.email || ''} ${reporter?.full_name || ''}`.toLowerCase().includes(term);
    });
    listEl.innerHTML = list.length
      ? list.map(report => reportCard(report, profiles)).join('')
      : '<div class="surface-card admin-empty">No reports match this filter.</div>';
    bindReportActions(listEl);
  };

  $$('[data-rtab]', content).forEach(btn => {
    btn.addEventListener('click', () => {
      reportsTab = btn.dataset.rtab;
      $$('[data-rtab]', content).forEach(b => b.classList.toggle('active', b.dataset.rtab === reportsTab));
      paintList();
    });
  });
  $('#report-search').addEventListener('input', paintList);
  paintList();
}

async function hydrateClaimProofs(root) {
  const wraps = $$('[data-proof-path]', root);
  for (const wrap of wraps) {
    const path = wrap.dataset.proofPath;
    if (!path) continue;
    if (path.startsWith('http://') || path.startsWith('https://')) {
      wrap.innerHTML = `<a class="claim-proof-link" href="${esc(path)}" target="_blank" rel="noopener noreferrer"><img class="claim-proof-img" src="${esc(path)}" alt="Claim proof" /><span>Open proof photo</span></a>`;
      continue;
    }
    const { data, error } = await supabase.storage.from('claim_proofs').createSignedUrl(path, 3600);
    if (error || !data?.signedUrl) {
      wrap.innerHTML = '<span class="claim-proof-loading">Proof photo unavailable</span>';
      continue;
    }
    wrap.innerHTML = `<a class="claim-proof-link" href="${esc(data.signedUrl)}" target="_blank" rel="noopener noreferrer"><img class="claim-proof-img" src="${esc(data.signedUrl)}" alt="Claim proof" /><span>Open proof photo</span></a>`;
  }
}

async function approveClaim(claimId, reportId, button) {
  button.disabled = true;
  const report = reportCache.find(item => String(item.id) === String(reportId));
  const claim = claimsCache.find(c => String(c.id) === String(claimId));
  const claimer = profilesCache.find(p => p.id === claim?.claimer_id);
  const now = new Date().toISOString();

  const { data: updatedReport, error: reportErr } = await supabase
    .from('reports')
    .update({ status: 'claimed', review_note: null, reviewed_at: now, reviewed_by: adminUser.id })
    .eq('id', reportId)
    .select('id')
    .maybeSingle();
  if (reportErr || !updatedReport) {
    toast(reportErr?.message || 'Could not mark report as claimed.', true);
    button.disabled = false;
    return;
  }

  const { data: updatedClaim, error: claimErr } = await supabase
    .from('claims')
    .update({ status: 'approved' })
    .eq('id', claimId)
    .eq('status', 'pending')
    .select('id')
    .maybeSingle();
  if (claimErr || !updatedClaim) {
    toast(claimErr?.message || 'Could not approve this claim.', true);
    button.disabled = false;
    return;
  }

  await logAdminAction({
    action: 'approve_claim',
    targetType: 'claim',
    targetId: claimId,
    targetLabel: `${report?.item_name || `Report #${reportId}`} (${claimer?.email || 'claimer'})`,
    reason: 'Ownership claim verified and approved',
    metadata: { report_id: reportId, claimer_id: claim?.claimer_id },
  });
  toast('Claim approved! Item marked as claimed.');
  renderView(currentView);
}

function rejectClaim(claimId, reportId) {
  const report = reportCache.find(item => String(item.id) === String(reportId));
  const claim = claimsCache.find(c => String(c.id) === String(claimId));
  const claimer = profilesCache.find(p => p.id === claim?.claimer_id);
  openConfirmAction({
    kicker: 'REJECT CLAIM',
    title: `Reject claim for "${report?.item_name || 'item'}"?`,
    description: 'The item will return to Unclaimed on the public board so the real owner can claim it.',
    confirmLabel: 'Reject claim',
    confirmTone: 'danger',
    onConfirm: async reason => {
      const { data: updatedReport, error: reportErr } = await supabase
        .from('reports')
        .update({ status: 'unclaimed' })
        .eq('id', reportId)
        .select('id')
        .maybeSingle();
      if (reportErr || !updatedReport) throw new Error(reportErr?.message || 'Could not return item to unclaimed.');

      const { data: updatedClaim, error: claimErr } = await supabase
        .from('claims')
        .update({ status: 'rejected' })
        .eq('id', claimId)
        .eq('status', 'pending')
        .select('id')
        .maybeSingle();
      if (claimErr || !updatedClaim) throw new Error(claimErr?.message || 'Could not reject this claim.');

      await logAdminAction({
        action: 'reject_claim',
        targetType: 'claim',
        targetId: claimId,
        targetLabel: `${report?.item_name || `Report #${reportId}`} (${claimer?.email || 'claimer'})`,
        reason,
        metadata: { report_id: reportId, claimer_id: claim?.claimer_id },
      });
      toast('Claim rejected. Item is available again.');
      renderView(currentView);
    },
  });
}

function bindReportActions(root) {
  $$('[data-approve]', root).forEach(button => button.addEventListener('click', () => approveReport(button.dataset.approve, button)));
  $$('[data-reject]', root).forEach(button => button.addEventListener('click', () => {
    pendingRejectId = button.dataset.reject;
    $('#reject-form').reset();
    $('#reject-dialog').showModal();
  }));
  $$('[data-approve-claim]', root).forEach(button => button.addEventListener('click', () => approveClaim(button.dataset.approveClaim, button.dataset.claimReport, button)));
  $$('[data-reject-claim]', root).forEach(button => button.addEventListener('click', () => rejectClaim(button.dataset.rejectClaim, button.dataset.claimReport)));
  $$('[data-msg-claimer]', root).forEach(button => button.addEventListener('click', () => openChatDialog({
    supabase,
    itemId: button.dataset.msgReport,
    currentUserId: adminUser.id,
    peerUserId: button.dataset.msgClaimer,
    title: button.dataset.msgTitle || 'Message claimer',
    adminMode: true,
  })));
  hydrateClaimProofs(root);
  $$('[data-resolve-report]', root).forEach(button => button.addEventListener('click', () => {
    const report = reportCache.find(item => String(item.id) === String(button.dataset.resolveReport));
    if (!report) return;
    openConfirmAction({
      kicker: 'RESOLVE REPORT',
      title: `Resolve & publish "${report.item_name || 'Report'}"?`,
      description: 'This clears the rejection note and publishes the report back to the public board.',
      confirmLabel: 'Resolve & publish',
      confirmTone: 'primary',
      onConfirm: async reason => {
        const { data, error } = await supabase
          .from('reports')
          .update({ status: 'unclaimed', review_note: null, reviewed_at: new Date().toISOString(), reviewed_by: adminUser.id })
          .eq('id', report.id)
          .select('id')
          .maybeSingle();
        if (error || !data) throw new Error(error?.message || 'Could not resolve this report.');
        await logAdminAction({
          action: 'resolve_report',
          targetType: 'report',
          targetId: report.id,
          targetLabel: report.item_name,
          reason,
        });
        toast('Report resolved and published.');
        renderView(currentView);
      },
    });
  }));
  $$('[data-remove-report]', root).forEach(button => button.addEventListener('click', () => {
    const report = reportCache.find(item => String(item.id) === String(button.dataset.removeReport));
    if (!report) return;
    openConfirmAction({
      kicker: 'REMOVE REPORT',
      title: `Remove "${report.item_name || 'Report'}"?`,
      description: 'Provide a clear reason for removing this report from public and dashboard views.',
      warning: 'Soft-delete: this report will be hidden from users and boards, logged in the audit trail, and recoverable from the Removed tab.',
      confirmLabel: 'Confirm removal',
      confirmTone: 'danger',
      onConfirm: async reason => {
        const now = new Date().toISOString();
        const { data, error } = await supabase
          .from('reports')
          .update({ deleted_at: now, deleted_by: adminUser.id, delete_reason: reason })
          .eq('id', report.id)
          .select('id')
          .maybeSingle();
        if (error || !data) throw new Error(error?.message || 'Could not remove this report.');
        await logAdminAction({
          action: 'remove_report',
          targetType: 'report',
          targetId: report.id,
          targetLabel: report.item_name,
          reason,
          metadata: { previous_status: report.status, category: report.category },
        });
        toast('Report removed and logged.');
        renderView(currentView);
      },
    });
  }));
  $$('[data-restore-report]', root).forEach(button => button.addEventListener('click', () => {
    const report = reportCache.find(item => String(item.id) === String(button.dataset.restoreReport));
    if (!report) return;
    openConfirmAction({
      kicker: 'RESTORE REPORT',
      title: `Restore "${report.item_name || 'Report'}"?`,
      description: 'Restoring makes this report visible again with its previous status.',
      confirmLabel: 'Restore report',
      confirmTone: 'primary',
      onConfirm: async reason => {
        const { data, error } = await supabase
          .from('reports')
          .update({ deleted_at: null, deleted_by: null, delete_reason: null })
          .eq('id', report.id)
          .select('id')
          .maybeSingle();
        if (error || !data) throw new Error(error?.message || 'Could not restore this report.');
        await logAdminAction({
          action: 'restore_report',
          targetType: 'report',
          targetId: report.id,
          targetLabel: report.item_name,
          reason,
        });
        toast('Report restored.');
        renderView(currentView);
      },
    });
  }));
  $$('.admin-report-card', root).forEach(card => {
    const idSource = card.querySelector('[data-approve],[data-reject],[data-remove-report],[data-restore-report]');
    const reportId = idSource?.dataset.approve || idSource?.dataset.reject || idSource?.dataset.removeReport || idSource?.dataset.restoreReport;
    const report = reportCache.find(item => String(item.id) === String(reportId));
    if (!report?.reporter_id) return;
    const actions = $('.admin-report-actions', card);
    if (!actions) return;
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'message-reporter-button';
    button.textContent = 'Message founder';
    button.addEventListener('click', () => openChatDialog({
      supabase,
      itemId: report.id,
      currentUserId: adminUser.id,
      peerUserId: report.reporter_id,
      title: `Message ${report.item_name || 'founder'}`,
      adminMode: true,
    }));
    actions.append(button);
  });
}

function renderMessages(messages, profiles, reports) {
  const threads = new Map();
  for (const message of messages) {
    const peerId = message.sender_id === adminUser.id ? message.receiver_id : message.sender_id;
    if (!peerId || !message.item_id) continue;
    const key = `${message.item_id}:${peerId}`;
    if (!threads.has(key)) threads.set(key, { itemId: message.item_id, peerId, last: message });
  }
  const rows = [...threads.values()].map(thread => {
    const person = profiles.find(profile => profile.id === thread.peerId);
    const report = reports.find(item => String(item.id) === String(thread.itemId));
    return { ...thread, name: person?.full_name || person?.email || 'User', itemName: report?.item_name || `Report #${thread.itemId}` };
  });
  const content = $('#admin-content');
  content.innerHTML = `<div class="admin-page-heading"><div><h1>Messages</h1><p>Reply to user questions about their reports.</p></div></div><div class="admin-message-list">${rows.length ? rows.map(thread => `<button type="button" class="admin-message-row" data-chat-report="${esc(thread.itemId)}" data-chat-user="${esc(thread.peerId)}"><span><strong>${esc(thread.name)} · ${esc(thread.itemName)}</strong><p>${esc(thread.last.content)}</p></span><small>${esc(new Date(thread.last.created_at).toLocaleString())}</small></button>`).join('') : '<div class="surface-card admin-empty">No report messages yet. Open a report and choose “Message founder” to start a conversation.</div>'}</div>`;
  $$('[data-chat-report]', content).forEach(button => {
    const thread = rows.find(row => String(row.itemId) === button.dataset.chatReport && row.peerId === button.dataset.chatUser);
    button.addEventListener('click', () => openChatDialog({
      supabase,
      itemId: button.dataset.chatReport,
      currentUserId: adminUser.id,
      peerUserId: button.dataset.chatUser,
      title: `Message ${thread?.name || 'user'}`,
      adminMode: true,
    }));
  });
}

async function approveReport(id, button) {
  button.disabled = true;
  const report = reportCache.find(item => String(item.id) === String(id));
  const { data, error } = await supabase
    .from('reports')
    .update({ status: 'unclaimed', review_note: null, reviewed_at: new Date().toISOString(), reviewed_by: adminUser.id })
    .eq('id', id)
    .eq('status', 'pending_review')
    .select('id')
    .maybeSingle();
  if (error || !data) {
    toast(error?.message || 'This report has already changed.', true);
    button.disabled = false;
    return;
  }
  await logAdminAction({
    action: 'approve_report',
    targetType: 'report',
    targetId: id,
    targetLabel: report?.item_name || `Report #${id}`,
    reason: 'Approved and published to public board',
  });
  toast('Report approved and published.');
  renderView(currentView);
}

$('#reject-form').addEventListener('submit', async event => {
  event.preventDefault();
  const note = String(new FormData(event.currentTarget).get('review_note') || '').trim();
  if (!note || !pendingRejectId) return;
  const button = $('button[type="submit"]', event.currentTarget);
  button.disabled = true;
  const report = reportCache.find(item => String(item.id) === String(pendingRejectId));
  const { data, error } = await supabase
    .from('reports')
    .update({ status: 'rejected', review_note: note, reviewed_at: new Date().toISOString(), reviewed_by: adminUser.id })
    .eq('id', pendingRejectId)
    .eq('status', 'pending_review')
    .select('id')
    .maybeSingle();
  button.disabled = false;
  if (error || !data) {
    toast(error?.message || 'This report has already changed.', true);
    return;
  }
  await logAdminAction({
    action: 'reject_report',
    targetType: 'report',
    targetId: pendingRejectId,
    targetLabel: report?.item_name || `Report #${pendingRejectId}`,
    reason: note,
  });
  $('#reject-dialog').close();
  pendingRejectId = null;
  toast('Report rejected and logged.');
  renderView(currentView);
});
$('#cancel-reject').addEventListener('click', () => $('#reject-dialog').close());

$('#action-confirm-form').addEventListener('submit', async event => {
  event.preventDefault();
  const reason = String(new FormData(event.currentTarget).get('reason') || '').trim();
  if (reason.length < 3) {
    toast('Please enter a reason (at least 3 characters).', true);
    return;
  }
  if (!pendingConfirmAction) return;
  const button = $('#submit-action-confirm');
  button.disabled = true;
  try {
    await pendingConfirmAction(reason);
    $('#action-confirm-dialog').close();
    pendingConfirmAction = null;
  } catch (err) {
    toast(err?.message || 'Action failed.', true);
    button.disabled = false;
  }
});
$('#cancel-action-confirm').addEventListener('click', () => {
  pendingConfirmAction = null;
  $('#action-confirm-dialog').close();
});

function renderUsers(profiles) {
  const content = $('#admin-content');
  const activeCount = profiles.filter(u => !u.deleted_at).length;
  const pendingCount = profiles.filter(u => !u.deleted_at && u.account_status === 'pending').length;
  const restrictedCount = profiles.filter(u => !u.deleted_at && ['suspended', 'denied'].includes(u.account_status)).length;
  const removedCount = profiles.filter(u => Boolean(u.deleted_at)).length;

  content.innerHTML = `
    <div class="admin-page-heading">
      <div>
        <h1>Manage users</h1>
        <p>Approve, suspend, deny, or soft-delete user accounts. All moderation actions require a reason and are audited.</p>
      </div>
      <input class="user-search" id="user-search" type="search" placeholder="Search name or email" />
    </div>
    <div class="admin-filter-tabs" role="tablist" aria-label="User filters">
      <button type="button" class="filter-tab${usersTab === 'active' ? ' active' : ''}" data-utab="active">All active (${activeCount})</button>
      <button type="button" class="filter-tab${usersTab === 'pending' ? ' active' : ''}" data-utab="pending">Pending (${pendingCount})</button>
      <button type="button" class="filter-tab${usersTab === 'restricted' ? ' active' : ''}" data-utab="restricted">Suspended / Denied (${restrictedCount})</button>
      <button type="button" class="filter-tab${usersTab === 'removed' ? ' active' : ''}" data-utab="removed">Removed (${removedCount})</button>
    </div>
    <div id="admin-user-list" class="admin-user-list"></div>
  `;
  $$('[data-utab]', content).forEach(btn => {
    btn.addEventListener('click', () => {
      usersTab = btn.dataset.utab;
      $$('[data-utab]', content).forEach(b => b.classList.toggle('active', b.dataset.utab === usersTab));
      filterUsers(profiles);
    });
  });
  $('#user-search').addEventListener('input', () => filterUsers(profiles));
  filterUsers(profiles);
}

function filterUsers(profiles) {
  const list = $('#admin-user-list');
  if (!list) return;
  const term = ($('#user-search').value || '').trim().toLowerCase();
  const visible = profiles.filter(user => {
    const matchesSearch = `${user.full_name || ''} ${user.email || ''}`.toLowerCase().includes(term);
    if (!matchesSearch) return false;
    if (usersTab === 'removed') return Boolean(user.deleted_at);
    if (user.deleted_at) return false;
    if (usersTab === 'pending') return user.account_status === 'pending';
    if (usersTab === 'restricted') return ['suspended', 'denied'].includes(user.account_status);
    return true;
  });

  list.innerHTML = visible.length ? visible.map(user => {
    const initial = (user.full_name || user.email || 'U').trim().charAt(0).toUpperCase();
    const isAdmin = user.role === 'admin';
    const isRemoved = Boolean(user.deleted_at);
    const statusText = isRemoved ? 'removed' : (user.account_status || 'pending');
    const reasonLine = isRemoved && user.delete_reason
      ? `<small class="user-reason-note is-danger">Removed: ${esc(user.delete_reason)}</small>`
      : user.status_reason && ['suspended', 'denied'].includes(user.account_status)
        ? `<small class="user-reason-note">Reason: ${esc(user.status_reason)}</small>`
        : '';

    return `<article class="surface-card admin-user-card${isRemoved ? ' is-removed' : ''}">
      <span class="admin-user-avatar" aria-hidden="true">${esc(initial)}</span>
      <div class="admin-user-meta">
        <div class="admin-user-title-row">
          <h3>${esc(user.full_name || 'NEU user')}</h3>
          <span class="user-status-pill status-${esc(statusText)}">${esc(statusText)}</span>
        </div>
        <p>${esc(user.email || '')}</p>
        ${reasonLine}
      </div>
      <span class="admin-user-role">${esc(user.role === 'admin' ? 'administrator' : (user.role || 'user')).toUpperCase()}</span>
      ${isRemoved ? `
        <div class="admin-user-actions">
          <button type="button" class="restore-button" data-restore-user="${esc(user.id)}">Restore account</button>
        </div>
      ` : `
        <select aria-label="Account status for ${esc(user.email)}" data-status="${esc(user.id)}"${isAdmin ? ' disabled' : ''}>
          <option value="pending"${user.account_status === 'pending' ? ' selected' : ''}>Pending</option>
          <option value="approved"${user.account_status === 'approved' ? ' selected' : ''}>Approved</option>
          <option value="suspended"${user.account_status === 'suspended' ? ' selected' : ''}>Suspended</option>
          <option value="denied"${user.account_status === 'denied' ? ' selected' : ''}>Denied</option>
        </select>
        <div class="admin-user-actions">
          <button type="button" class="save-user" data-save-user="${esc(user.id)}"${isAdmin ? ' disabled' : ''}>Save status</button>
          <button type="button" class="remove-button" data-remove-user="${esc(user.id)}"${isAdmin ? ' disabled' : ''}>Remove</button>
        </div>
      `}
    </article>`;
  }).join('') : '<div class="surface-card admin-empty">No users match this filter.</div>';

  $$('[data-save-user]', list).forEach(button => button.addEventListener('click', () => updateUser(button.dataset.saveUser, button)));
  $$('[data-remove-user]', list).forEach(button => button.addEventListener('click', () => removeUser(button.dataset.removeUser)));
  $$('[data-restore-user]', list).forEach(button => button.addEventListener('click', () => restoreUser(button.dataset.restoreUser)));
}

async function updateUser(id, button) {
  const user = profilesCache.find(p => p.id === id);
  const status = $(`[data-status="${CSS.escape(id)}"]`).value;
  if (!user) return;

  if (status === 'suspended' || status === 'denied') {
    const isSuspend = status === 'suspended';
    openConfirmAction({
      kicker: isSuspend ? 'SUSPEND ACCOUNT' : 'DENY ACCOUNT',
      title: `${isSuspend ? 'Suspend' : 'Deny'} ${user.full_name || user.email}?`,
      description: 'Provide a reason for restricting this account. It will be recorded in the administrator audit log.',
      warning: isSuspend
        ? 'The user will be blocked from signing in or submitting reports/claims until restored.'
        : 'This account will be marked denied and counted in Analytics.',
      confirmLabel: isSuspend ? 'Confirm suspension' : 'Confirm denial',
      confirmTone: 'danger',
      onConfirm: async reason => {
        const now = new Date().toISOString();
        const { data, error } = await supabase
          .from('profiles')
          .update({ account_status: status, status_reason: reason, status_updated_at: now })
          .eq('id', id)
          .select('id')
          .maybeSingle();
        if (error || !data) throw new Error(error?.message || 'Could not update this account.');
        await logAdminAction({
          action: isSuspend ? 'suspend_user' : 'deny_user',
          targetType: 'profile',
          targetId: id,
          targetLabel: user.email || user.full_name,
          reason,
          metadata: { previous_status: user.account_status, new_status: status },
        });
        toast(`Account ${status} and logged.`);
        renderView('users');
      },
    });
    return;
  }

  button.disabled = true;
  button.textContent = 'Saving…';
  const now = new Date().toISOString();
  const { data, error } = await supabase
    .from('profiles')
    .update({ account_status: status, status_reason: null, status_updated_at: now })
    .eq('id', id)
    .select('id')
    .maybeSingle();
  button.disabled = false;
  button.textContent = 'Save status';
  if (error || !data) {
    toast(error?.message || 'Could not update this account.', true);
    return;
  }
  await logAdminAction({
    action: status === 'approved' ? 'approve_user' : 'update_user_status',
    targetType: 'profile',
    targetId: id,
    targetLabel: user.email || user.full_name,
    reason: `Account status updated to ${status}`,
    metadata: { previous_status: user.account_status, new_status: status },
  });
  toast('User access updated.');
  renderView('users');
}

function removeUser(id) {
  const user = profilesCache.find(p => p.id === id);
  if (!user) return;
  openConfirmAction({
    kicker: 'REMOVE ACCOUNT (SOFT-DELETE)',
    title: `Remove ${user.full_name || user.email}?`,
    description: 'Enter a clear reason for removing this account.',
    warning: 'Soft-delete: this account will be hidden from active lists, blocked from app access, and logged in the audit trail. You can restore it later from the Removed tab.',
    confirmLabel: 'Remove account',
    confirmTone: 'danger',
    onConfirm: async reason => {
      const now = new Date().toISOString();
      const { data, error } = await supabase
        .from('profiles')
        .update({
          account_status: 'suspended',
          status_reason: reason,
          status_updated_at: now,
          deleted_at: now,
          deleted_by: adminUser.id,
          delete_reason: reason,
        })
        .eq('id', id)
        .select('id')
        .maybeSingle();
      if (error || !data) throw new Error(error?.message || 'Could not remove this account.');
      await logAdminAction({
        action: 'soft_delete_user',
        targetType: 'profile',
        targetId: id,
        targetLabel: user.email || user.full_name,
        reason,
        metadata: { previous_status: user.account_status },
      });
      toast('Account removed and logged.');
      renderView('users');
    },
  });
}

function restoreUser(id) {
  const user = profilesCache.find(p => p.id === id);
  if (!user) return;
  openConfirmAction({
    kicker: 'RESTORE ACCOUNT',
    title: `Restore ${user.full_name || user.email}?`,
    description: 'Provide a reason for restoring this account back to Approved status.',
    confirmLabel: 'Restore account',
    confirmTone: 'primary',
    onConfirm: async reason => {
      const now = new Date().toISOString();
      const { data, error } = await supabase
        .from('profiles')
        .update({
          account_status: 'approved',
          status_reason: null,
          status_updated_at: now,
          deleted_at: null,
          deleted_by: null,
          delete_reason: null,
        })
        .eq('id', id)
        .select('id')
        .maybeSingle();
      if (error || !data) throw new Error(error?.message || 'Could not restore this account.');
      await logAdminAction({
        action: 'restore_user',
        targetType: 'profile',
        targetId: id,
        targetLabel: user.email || user.full_name,
        reason,
      });
      toast('Account restored.');
      renderView('users');
    },
  });
}

function renderAuditLog(auditLogs) {
  const content = $('#admin-content');
  content.innerHTML = `
    <div class="admin-page-heading">
      <div>
        <h1>Administrator Audit Log</h1>
        <p>Immutable record of administrator account removals, suspensions, report removals, and moderation decisions.</p>
      </div>
      <input class="user-search" id="audit-search" type="search" placeholder="Search administrator, target, or reason" />
    </div>
    <div class="admin-filter-tabs" role="tablist" aria-label="Audit log filters">
      <button type="button" class="filter-tab${auditFilter === 'all' ? ' active' : ''}" data-atab="all">All (${auditLogs.length})</button>
      <button type="button" class="filter-tab${auditFilter === 'profile' ? ' active' : ''}" data-atab="profile">Accounts (${auditLogs.filter(l => l.target_type === 'profile').length})</button>
      <button type="button" class="filter-tab${auditFilter === 'report' ? ' active' : ''}" data-atab="report">Reports (${auditLogs.filter(l => l.target_type === 'report').length})</button>
    </div>
    <div id="admin-audit-list" class="admin-audit-list"></div>
  `;

  const paintAudit = () => {
    const term = ($('#audit-search').value || '').trim().toLowerCase();
    const visible = auditLogs.filter(log => {
      if (auditFilter !== 'all' && log.target_type !== auditFilter) return false;
      if (!term) return true;
      return `${log.admin_email || ''} ${log.action || ''} ${log.target_label || ''} ${log.reason || ''}`.toLowerCase().includes(term);
    });
    const listEl = $('#admin-audit-list');
    listEl.innerHTML = visible.length
      ? visible.map(log => {
          const isDestructive = ['remove_report', 'reject_report', 'suspend_user', 'deny_user', 'soft_delete_user'].includes(log.action);
          return `<article class="surface-card admin-audit-row">
            <div class="audit-row-top">
              <span class="queue-tag${isDestructive ? ' rejected' : ''}">${esc(log.action.replaceAll('_', ' '))}</span>
              <strong>${esc(log.target_label || log.target_id)}</strong>
              <small class="audit-target-type">${esc(log.target_type)}</small>
              <small class="audit-time">${esc(new Date(log.created_at).toLocaleString())}</small>
            </div>
            <p class="audit-reason">Reason: ${esc(log.reason)}</p>
            <small class="audit-admin">Administrator: ${esc(log.admin_email || log.admin_id)}</small>
          </article>`;
        }).join('')
      : '<div class="surface-card admin-empty">No audit entries recorded yet.</div>';
  };

  $$('[data-atab]', content).forEach(btn => {
    btn.addEventListener('click', () => {
      auditFilter = btn.dataset.atab;
      $$('[data-atab]', content).forEach(b => b.classList.toggle('active', b.dataset.atab === auditFilter));
      paintAudit();
    });
  });
  $('#audit-search').addEventListener('input', paintAudit);
  paintAudit();
}

$$('.password-toggle').forEach(button => {
  button.addEventListener('click', () => {
    const input = button.closest('.password-field')?.querySelector('input');
    if (!input) return;
    const show = input.type === 'password';
    input.type = show ? 'text' : 'password';
    button.setAttribute('aria-pressed', String(show));
    button.setAttribute('aria-label', show ? 'Hide password' : 'Show password');
    button.title = show ? 'Hide password' : 'Show password';
  });
});

$$('[data-view]').forEach(button => button.addEventListener('click', () => renderView(button.dataset.view)));
$('#admin-refresh').addEventListener('click', () => renderView(currentView));
$('#admin-logout').addEventListener('click', () => supabase.auth.signOut());
$$('[data-theme-set]').forEach(button => button.addEventListener('click', () => {
  requestAnimationFrame(() => refreshAnalyticsThemeIfVisible());
}));

$('#forgot-password').addEventListener('click', async event => {
  event.preventDefault();
  const email = String($('[name="email"]', '#admin-login-form').value || '').trim();
  const message = $('#admin-login-message');
  if (!email) { message.textContent = 'Enter your administrator email first.'; return; }
  message.textContent = '';
  const { error } = await supabase.auth.resetPasswordForEmail(email, { redirectTo: `${window.location.origin}/admin/` });
  message.textContent = error ? error.message : 'If this account exists, a password reset link has been sent.';
});

$('#password-reset-form').addEventListener('submit', async event => {
  event.preventDefault();
  const password = String(new FormData(event.currentTarget).get('password') || '');
  const message = $('#password-reset-message');
  const button = $('button[type="submit"]', event.currentTarget);
  message.textContent = '';
  button.disabled = true;
  const { error } = await supabase.auth.updateUser({ password });
  button.disabled = false;
  if (error) { message.textContent = error.message; return; }
  $('#password-reset-dialog').close();
  toast('Password updated. Signing you in…');
  const { data: { session } } = await supabase.auth.getSession();
  await verifyAndEnter(session);
});

$('#admin-login-form').addEventListener('submit', async event => {
  event.preventDefault();
  const form = new FormData(event.currentTarget);
  const message = $('#admin-login-message');
  const button = $('button[type="submit"]', event.currentTarget);
  message.textContent = '';
  button.disabled = true;
  button.textContent = 'Signing in…';
  const { data, error } = await supabase.auth.signInWithPassword({
    email: String(form.get('email')).trim(),
    password: String(form.get('password')),
  });
  button.disabled = false;
  button.textContent = 'Sign in to Administrator';
  if (error) { message.textContent = error.message; return; }
  await verifyAndEnter(data.session);
});

supabase.auth.onAuthStateChange((event, nextSession) => {
  if (event === 'PASSWORD_RECOVERY') $('#password-reset-dialog').showModal();
  if (!nextSession) { adminUser = null; showPortal(false); }
});

const { data: { session } } = await supabase.auth.getSession();
await verifyAndEnter(session);
