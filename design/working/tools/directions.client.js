(function () {
  var lb = document.getElementById('lb'), lbImg = document.getElementById('lbImg');
  function open(src, alt) {
    lbImg.src = src; lbImg.alt = alt || '';
    if (lb.showModal) lb.showModal(); else lb.setAttribute('open', '');
  }
  function close() { if (lb.close) lb.close(); else lb.removeAttribute('open'); }
  document.addEventListener('click', function (e) {
    var t = e.target.closest('[data-full]');
    if (t) { var im = t.querySelector('img'); open(t.getAttribute('data-full'), im ? im.alt : 'App icon, enlarged'); return; }
    if (e.target === lb || e.target === lbImg || e.target.id === 'lbClose') close();
  });

  var form = document.getElementById('pickForm'), out = document.getElementById('pickOut'), status = document.getElementById('pickStatus');
  form.addEventListener('submit', function (e) {
    e.preventDefault();
    var pick = form.querySelector('input[name="pick"]:checked');
    var notes = document.getElementById('pickNotes').value.trim();
    if (!pick && !notes) { status.textContent = 'Choose a direction or write a note first.'; return; }
    var text = 'Visual direction: ' + (pick ? pick.value : 'not chosen yet') + (notes ? '\nChanges: ' + notes : '');
    out.hidden = false; out.value = text;
    function fallback() { out.focus(); out.select(); status.textContent = 'Copying is blocked here. The answer is selected below: copy it by hand.'; }
    try {
      navigator.clipboard.writeText(text).then(function () { status.textContent = 'Copied. Paste it into the chat.'; }, fallback);
    } catch (err) { fallback(); }
  });
})();
