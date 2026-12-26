import 'dart:convert';

import 'src/rust/api.dart' show Content, Picture;

// Mensaje con formato de la demo: colores, columnas, un enlace, una imagen incrustada y
// otra de internet, que no se llega a pedir.
Content demoNewsletter(String text) => Content(
  text: text,
  html: _html,
  pictures: [Picture(id: 'estante', data: base64Decode(_shelf))],
  attachments: const [],
);

const _html = '''
<div style="font-family:Arial;color:#222;max-width:640px">
<img src="cid:estante" width="640" alt="Estantería de la biblioteca">
<h2 style="color:#1f4ac0;margin:18px 0 6px">Nuevas lecturas</h2>
<p>Ya podéis <b>reservar</b> los nuevos ejemplares en el <span style="background-color:#ffe9a8">recreo</span>.</p>
<table width="100%" cellpadding="8" style="border-collapse:collapse">
<tr style="background-color:#1f4ac0;color:#ffffff"><th align="left" width="60%">Título</th><th align="left">Curso</th><th align="right">Ejemplares</th></tr>
<tr><td style="border-bottom:1px solid #ddd">El reloj de arena</td><td style="border-bottom:1px solid #ddd">1.º ESO</td><td align="right" style="border-bottom:1px solid #ddd">12</td></tr>
<tr><td style="border-bottom:1px solid #ddd">Cuentos del patio</td><td style="border-bottom:1px solid #ddd">2.º ESO</td><td align="right" style="border-bottom:1px solid #ddd">8</td></tr>
</table>
<p><a href="https://example.org/biblioteca" style="color:#a3266b;font-weight:bold">Ver la lista completa</a> »</p>
<p><img src="https://example.org/firma.png" width="180" alt="Biblioteca del centro"></p>
</div>''';

const _shelf =
    'iVBORw0KGgoAAAANSUhEUgAAAoAAAAB4CAMAAABVTbNMAAAAD1BMVEUfSsDwwErDOi7///+P'
    'sOjnLLeDAAABc0lEQVR42u3SSxaEIAxFQfzsf83Oc5gREUzdBbxuQ7UmSZIkSZIkSZIkSZIk'
    'SZIkSZIkSZIkaY2O2Dd/44x5GQABFIBgAwigAAQbQAABBNAugAACCKDdn8AG0C6AHrTubgrA'
    'K+bwdgG0C+Dgh4ANIIB2AQQbQAABBBBsAAEEEEC7AAIIIIB294cNoF0APWjd3RcB3jGHtwug'
    'XQAHPwRsAAG0CyDYAAIIIIBgAwgKgADaBdCDAgig3Z1gA2gXQA9ad3c6wP4PelAAAbQLYPaH'
    'gAIggHYBBBtAAAEEEGwAQQEQQLsAggIggHbX3J0u3q5dAO0CaNcugHYBtAsggHYBtAsggHYB'
    'tAugA9kF0C6ADmQXQLsAOrxdAO0C6PB2AbQLoMPbBdAugA5vF0C7ADq8XQDtAujwdgG0C6DD'
    '2wXQLoAObxdAuwA6vF0A7QJo1y6AdgG0axdAuwDatQugXQDtAgigXQDtAgig3UUASpIkSZIk'
    'KbsHOYUzQipL1Z8AAAAASUVORK5CYII=';
