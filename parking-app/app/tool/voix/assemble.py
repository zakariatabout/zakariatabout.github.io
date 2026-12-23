#!/usr/bin/env python3
"""Réunit les phrases enregistrées en un seul fichier, embarqué par l'app.

    python3 tool/voix/assemble.py <dossier des .wav> assets/voix/femme

Chaque phrase de phrases.txt a son fichier « code.wav » (24 kHz, mono, 16 bits).
Silences coupés, volume égalisé, puis codage IMA ADPCM : un vrai fichier WAV,
quatre fois plus léger, que l'app décode seule. L'index donne, pour chaque code,
son premier échantillon et leur nombre.
"""
import json
import os
import site
import subprocess
import sys
import wave

sys.path.append(site.getusersitepackages())
import numpy as np  # noqa: E402

RATE = 24000
LEVEL = 10 ** (-17 / 20)  # volume moyen de la voix
CEILING = 10 ** (-1.5 / 20)


def read(path):
    with wave.open(path) as file:
        shape = (file.getnchannels(), file.getsampwidth(), file.getframerate())
        if shape != (1, 2, RATE):
            raise SystemExit(f'{path} : {shape}, attendu mono 16 bits {RATE} Hz')
        data = file.readframes(file.getnframes())
    return np.frombuffer(data, '<i2').astype(np.float32) / 32768


def clean(sound):
    """Silences coupés, bords adoucis, volume égalisé."""
    frame = RATE // 100
    count = len(sound) // frame
    energy = np.sqrt((sound[: count * frame].reshape(count, frame) ** 2).mean(1))
    loud = np.where(energy > energy.max() * 0.02)[0]
    start = max(0, loud[0] * frame - RATE // 50)
    end = min(len(sound), (loud[-1] + 1) * frame + RATE // 25)
    sound = sound[start:end].copy()
    fade = RATE // 200
    sound[:fade] *= np.linspace(0, 1, fade)
    sound[-fade:] *= np.linspace(1, 0, fade)
    voice = energy[energy > energy.max() * 0.1]
    gain = min(LEVEL / np.sqrt((voice**2).mean()), CEILING / np.abs(sound).max())
    return sound * gain


def main(folder, output):
    here = os.path.dirname(os.path.abspath(__file__))
    with open(os.path.join(here, 'phrases.txt'), encoding='utf-8') as file:
        codes = [line.split(' = ')[0] for line in file if ' = ' in line]
    index, parts, at = {}, [], 0
    for code in codes:
        sound = clean(read(os.path.join(folder, f'{code}.wav')))
        index[code] = [at, len(sound)]
        parts.append(sound)
        at += len(sound)
    data = (np.concatenate(parts) * 32767).round().astype('<i2').tobytes()
    os.makedirs(os.path.dirname(output), exist_ok=True)
    subprocess.run(
        ['ffmpeg', '-v', 'error', '-y', '-f', 's16le', '-ar', str(RATE)]
        + ['-ac', '1', '-i', '-', '-c:a', 'adpcm_ima_wav', '-map_metadata', '-1']
        + ['-fflags', '+bitexact', '-flags', '+bitexact', f'{output}.wav'],
        input=data,
        check=True,
    )
    with open(f'{output}.json', 'w', encoding='utf-8') as file:
        json.dump(index, file, separators=(',', ':'))
    print(f'{len(codes)} phrases, {at / RATE:.0f} s, '
          f'{os.path.getsize(output + ".wav") / 1e6:.1f} Mo')


if __name__ == '__main__':
    main(*sys.argv[1:])
