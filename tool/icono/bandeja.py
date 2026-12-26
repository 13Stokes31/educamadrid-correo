#!/usr/bin/env python3
"""Dibuja los iconos del panel: un sobre macizo de un solo color y, arriba a la derecha, una
circunferencia con los mensajes sin leer, de 1 a 99 y «99+». Por dentro es un hueco, así que
se ve el color del panel, sea claro u oscuro. Plasma pinta el resto con el de su texto.

Van hechos de antemano porque los paneles piden un archivo, no un dibujo. Necesita fontTools
y skia-pathops (paquetes python-fonttools y python-skia-pathops)."""
from pathlib import Path

import pathops
from fontTools.pens.boundsPen import BoundsPen
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

RAIZ = Path(__file__).resolve().parents[2]
SALIDA = RAIZ / "linux/bandeja/icons"
# Solapa, lado izquierdo, parte de abajo y lado derecho, en una cuadrícula de 22 x 22.
SOBRE = [
    [(1, 4), (21, 4), (21, 4.6), (11, 12.6), (1, 4.6)],
    [(1, 6.4), (6.6, 10.9), (1, 16.5)],
    [(7.7, 11.8), (11, 14.4), (14.3, 11.8), (21, 18.4), (21, 19), (1, 19), (1, 18.4)],
    [(21, 6.4), (21, 16.5), (15.4, 10.9)],
]
# La circunferencia: centro, radio por fuera y grosor. Lo de dentro es hueco.
X, Y, RADIO, GROSOR = 15.3, 6.7, 6.7, 1.1
# Altura y anchura del número, según cuántas cifras tenga.
MEDIDAS = {1: (8, 1), 2: (6.3, 0.84), 3: (5.1, 0.72)}

letra = TTFont(RAIZ / "assets/letra/SchibstedGrotesk.ttf")
letra = instantiateVariableFont(letra, {"wght": 800})
dibujos, nombres = letra.getGlyphSet(), letra.getBestCmap()


# Con número, algo más pequeño y hacia abajo a la izquierda, para que el círculo asome.
def sobre(con_numero):
    camino = pathops.Path()
    pluma = camino.getPen()
    if con_numero:
        pluma = TransformPen(pluma, (0.93, 0, 0, 0.93, -0.53, 2.58))
    for trozo in SOBRE:
        pluma.moveTo(trozo[0])
        for punto in trozo[1:]:
            pluma.lineTo(punto)
        pluma.closePath()
    return camino


def circulo(x, y, r):
    camino, k = pathops.Path(), r * 0.5523
    pluma = camino.getPen()
    pluma.moveTo((x + r, y))
    pluma.curveTo((x + r, y + k), (x + k, y + r), (x, y + r))
    pluma.curveTo((x - k, y + r), (x - r, y + k), (x - r, y))
    pluma.curveTo((x - r, y - k), (x - k, y - r), (x, y - r))
    pluma.curveTo((x + k, y - r), (x + r, y - k), (x + r, y))
    pluma.closePath()
    return camino


def numero(pluma, texto, x, y, alto, ancho):
    caja = BoundsPen(dibujos)
    dibujos[nombres[ord("8")]].draw(caja)
    _, abajo, _, arriba = caja.bounds
    escala = alto / (arriba - abajo)
    lugar, letras = 0, []
    for c in texto:
        letras.append((nombres[ord(c)], lugar))
        lugar += letra["hmtx"][nombres[ord(c)]][0] - 20
    caja = BoundsPen(dibujos)
    for nombre, desde in letras:
        dibujos[nombre].draw(TransformPen(caja, (1, 0, 0, 1, desde, 0)))
    medio = (caja.bounds[0] + caja.bounds[2]) / 2
    for nombre, desde in letras:
        dibujos[nombre].draw(
            TransformPen(
                pluma,
                (escala * ancho, 0, 0, -escala, x + (desde - medio) * escala * ancho, y + (abajo + arriba) / 2 * escala),
            )
        )


def guarda(nombre, texto):
    pluma = SVGPathPen(dibujos, ntos=lambda n: f"{n:.2f}".rstrip("0").rstrip("."))
    dibujo = sobre(bool(texto))
    if texto:
        dibujo = pathops.op(dibujo, circulo(X, Y, RADIO), pathops.PathOp.UNION)
        dibujo = pathops.op(dibujo, circulo(X, Y, RADIO - GROSOR), pathops.PathOp.DIFFERENCE)
        numero(pluma, texto, X, Y, *MEDIDAS[len(texto)])
    dibujo.draw(pluma)
    (SALIDA / f"{nombre}.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" width="22" height="22" viewBox="0 0 22 22">\n'
        '  <defs><style id="current-color-scheme" type="text/css">.ColorScheme-Text { color: #232629; }</style></defs>\n'
        f'  <path class="ColorScheme-Text" fill="currentColor" d="{pluma.getCommands()}"/>\n</svg>\n'
    )


SALIDA.mkdir(parents=True, exist_ok=True)
guarda("buzon-panel-0", "")
for n in range(1, 100):
    guarda(f"buzon-panel-{n}", str(n))
guarda("buzon-panel-100", "99+")
