"""Makes the check-off sounds from scratch: python3 docs/make-sounds.py Sources/Resources/Sounds"""
import math, struct, sys, wave

RATE = 44100

def note(out, start, frequency, length, volume, partials):
    first = int(start * RATE)
    for i in range(int(length * RATE)):
        t = i / RATE
        attack = min(1, t / 0.003)
        release = min(1, (length - t) / 0.03)
        value = sum(
            level * math.exp(-t * decay) * math.sin(2 * math.pi * frequency * ratio * t)
            for ratio, level, decay in partials
        )
        out[first + i] += volume * attack * release * value

def save(name, seconds, notes):
    out = [0.0] * int(seconds * RATE + 1)
    for arguments in notes:
        note(out, *arguments)
    peak = max(map(abs, out))
    data = b"".join(struct.pack("<h", int(0.5 * 32767 * value / peak)) for value in out)
    with wave.open(f"{sys.argv[1]}/{name}.wav", "wb") as file:
        file.setnchannels(1)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(data)

# Partials are (frequency ratio, level, decay per second).
MALLET = [(1, 1, 22), (3.93, 0.35, 60), (9.2, 0.12, 120)]
BELL = [(1, 1, 3.2), (2, 0.35, 5), (3.01, 0.15, 8), (5.4, 0.06, 14)]
G5, C6, E6, G6, C7 = 783.99, 1046.5, 1318.5, 1568, 2093

# A quick wooden "ta-tick" that steps up.
save("CheckOff", 0.32, [(0, G5, 0.2, 0.7, MALLET), (0.055, C6, 0.26, 1, MALLET)])
# It opens with the same two notes, then rises into a chord that rings out.
save("BarFull", 1.9, [
    (0, G5, 0.2, 0.7, MALLET), (0.055, C6, 0.26, 1, MALLET),
    (0.17, C6, 1.5, 0.5, BELL), (0.27, E6, 1.5, 0.5, BELL),
    (0.37, G6, 1.5, 0.5, BELL), (0.49, C7, 1.4, 0.45, BELL),
])
