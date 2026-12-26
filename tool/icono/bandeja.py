#!/usr/bin/env python3
"""Dibuja los iconos del panel: un sobre de línea fina y, arriba a la derecha, una
circunferencia con los mensajes sin leer, de 1 a 99 y «99+». Nada va relleno, así que se ve el
color del panel, sea claro u oscuro. Plasma pinta las líneas con el color de su texto.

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
# El sobre, en una cuadrícula de 22 x 22, y el grosor de su línea.
IZQUIERDA, ARRIBA, DERECHA, ABAJO, LINEA = 1, 4, 21, 19, 1.25
# La circunferencia: centro, radio por fuera, grosor y separación del sobre.
X, Y, RADIO, GROSOR, HUECO = 15.3, 6.7, 6.7, 1.15, 0.9
# Altura y anchura del número, según cuántas cifras tenga.
MEDIDAS = {1: (8, 1), 2: (6.3, 0.84), 3: (5.1, 0.72)}

letra = TTFont(RAIZ / "assets/letra/SchibstedGrotesk.ttf")
letra = instantiateVariableFont(letra, {"wght": 800})
dibujos, nombres = letra.getGlyphSet(), letra.getBestCmap()


def linea(puntos):
    camino = pathops.Path()
    pluma = camino.getPen()
    pluma.moveTo(puntos[0])
    for punto in puntos[1:]:
        pluma.lineTo(punto)
    pluma.endPath()
    camino.stroke(LINEA, pathops.LineCap.SQUARE_CAP, pathops.LineJoin.MITER_JOIN, 4)
    return camino


def sobre():
    # La línea se dibuja a los dos lados: se mete medio grosor para no salirse.
    m = LINEA / 2
    a, b, c, d = IZQUIERDA + m, ARRIBA + m, DERECHA - m, ABAJO - m
    borde = linea([(a, b), (c, b), (c, d), (a, d), (a, b)])
    # Empieza dentro del borde: si no, las puntas asoman por las esquinas.
    cierre = linea([(a + 0.6, b + 0.75), ((a + c) / 2, 12.6), (c - 0.6, b + 0.75)])
    return pathops.op(borde, cierre, pathops.PathOp.UNION)


def encogido(camino):
    # Con número, algo más pequeño y hacia abajo a la izquierda, para que la circunferencia asome.
    otro = pathops.Path()
    camino.draw(TransformPen(otro.getPen(), (0.93, 0, 0, 0.93, -0.53, 2.58)))
    return otro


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
    dibujo = sobre()
    if texto:
        dibujo = pathops.op(encogido(dibujo), circulo(X, Y, RADIO + HUECO), pathops.PathOp.DIFFERENCE)
        aro = pathops.op(circulo(X, Y, RADIO), circulo(X, Y, RADIO - GROSOR), pathops.PathOp.DIFFERENCE)
        dibujo = pathops.op(dibujo, aro, pathops.PathOp.UNION)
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
