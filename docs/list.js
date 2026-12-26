// Reads the shared list from the part of the address after "#", checks it,
// and points the button at the app. Nothing is sent anywhere.
(function () {
  'use strict';
  var MAX_TITLES = 40;
  var summary = document.getElementById('summary');
  var openRow = document.getElementById('open-row');
  var open = document.getElementById('open');
  var help = document.getElementById('help');

  // Exactly "v=1&i=" followed by 1 to 40 ids such as m027205 or t11399.
  var match = /^#v=1&i=([mt][0-3][1-9][0-9]{0,8}(?:\.[mt][0-3][1-9][0-9]{0,8}){0,39})$/
    .exec(window.location.hash);

  if (!match) {
    summary.textContent =
      'This link is incomplete or damaged. Ask the sender to share it again.';
    return;
  }

  var count = match[1].split('.').length;
  if (count > MAX_TITLES) return;
  summary.textContent =
    count === 1 ? 'It has 1 title.' : 'It has ' + count + ' titles.';
  // Built only from the checked text above.
  open.setAttribute('href', 'cineswipe://list?v=1&i=' + match[1]);
  openRow.hidden = false;
  help.hidden = false;
})();
