"""Isolated service used by the Flutter/Python regression test (no network TTS)."""
import sys
from pathlib import Path
import wave
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import engine
import server

async def local_voice(text, output_path, voice):
    import numpy as np
    with wave.open(str(output_path), 'wb') as audio:
        audio.setnchannels(1); audio.setsampwidth(2); audio.setframerate(24000)
        audio.writeframes((np.sin(2*np.pi*440*np.arange(9600)/24000)*8000).astype(np.int16).tobytes())

engine.create_voice = local_voice
http = server.ThreadingHTTPServer(('127.0.0.1', 0), server.Handler)
print(f'READY {http.server_port}', flush=True)
http.serve_forever()
