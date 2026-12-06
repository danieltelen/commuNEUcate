export function openChatDialog({supabase, itemId, currentUserId, peerUserId, title, adminMode = false}) {
  document.querySelector('#shared-chat-dialog')?.remove();
  const dialog = document.createElement('dialog');
  dialog.id = 'shared-chat-dialog';
  dialog.className = 'shared-chat-dialog';
  dialog.innerHTML = `<form method="dialog" class="shared-chat-close"><button aria-label="Close chat">×</button></form>
    <div class="shared-chat-head"><span class="section-kicker">${adminMode ? 'REPORTER SUPPORT' : 'OSAS SUPPORT'}</span><h2>${escapeHtml(title)}</h2><p>Messages are attached to this item report.</p></div>
    <div class="shared-chat-messages" role="log" aria-live="polite"><div class="shared-chat-empty">Loading messages…</div></div>
    <form class="shared-chat-form"><label class="sr-only" for="shared-chat-input">Message</label><textarea id="shared-chat-input" rows="2" maxlength="2000" placeholder="Write a message…" required></textarea><button class="primary-button" type="submit">Send</button></form>
    <p class="shared-chat-error" role="status"></p>`;
  document.body.append(dialog);
  const list = dialog.querySelector('.shared-chat-messages');
  const form = dialog.querySelector('.shared-chat-form');
  const input = dialog.querySelector('#shared-chat-input');
  const errorNode = dialog.querySelector('.shared-chat-error');
  const supportUserMode = !adminMode && (!peerUserId || peerUserId === currentUserId);

  function isConversationMessage(message) {
    if (adminMode) {
      return message.sender_id === peerUserId || message.receiver_id === peerUserId ||
        (message.sender_id === peerUserId && message.receiver_id === peerUserId);
    }
    if (supportUserMode) {
      return (message.sender_id === currentUserId && message.receiver_id === currentUserId) ||
        (message.receiver_id === currentUserId && message.sender_id !== currentUserId);
    }
    return (message.sender_id === currentUserId && message.receiver_id === peerUserId) ||
      (message.sender_id === peerUserId && message.receiver_id === currentUserId);
  }

  async function refresh() {
    const {data, error} = await supabase.from('messages').select('*').eq('item_id', itemId).order('created_at', {ascending:true});
    if (error) { errorNode.textContent = error.message; return; }
    const messages = (data || []).filter(isConversationMessage);
    list.innerHTML = messages.length ? messages.map(message => {
      const mine = message.sender_id === currentUserId;
      const label = mine ? 'You' : 'OSAS Administrator';
      return `<article class="shared-chat-message${mine ? ' mine' : ''}"><small>${label} · ${formatDate(message.created_at)}</small><p>${escapeHtml(message.content)}</p></article>`;
    }).join('') : '<div class="shared-chat-empty">No messages yet. Send a message to start the conversation.</div>';
    list.scrollTop = list.scrollHeight;
  }

  form.addEventListener('submit', async event => {
    event.preventDefault();
    const content = input.value.trim();
    if (!content) return;
    const button = form.querySelector('button');
    button.disabled = true;
    errorNode.textContent = '';
    const receiverId = adminMode ? peerUserId : (supportUserMode ? currentUserId : peerUserId);
    const {error} = await supabase.from('messages').insert({item_id:itemId, sender_id:currentUserId, receiver_id:receiverId, content});
    button.disabled = false;
    if (error) { errorNode.textContent = error.message; return; }
    input.value = '';
    await refresh();
    input.focus();
  });

  const channel = supabase.channel(`shared-chat-${itemId}-${currentUserId}-${Date.now()}`)
    .on('postgres_changes', {event:'*', schema:'public', table:'messages', filter:`item_id=eq.${itemId}`}, refresh)
    .subscribe();
  dialog.addEventListener('close', () => { supabase.removeChannel(channel); dialog.remove(); });
  dialog.showModal();
  void refresh();
  input.focus();
}

function escapeHtml(value) {
  return String(value ?? '').replace(/[&<>"']/g, char => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[char]));
}

function formatDate(value) {
  const date = new Date(value);
  return Number.isNaN(date.getTime()) ? '' : date.toLocaleString([], {month:'short', day:'numeric', hour:'numeric', minute:'2-digit'});
}
