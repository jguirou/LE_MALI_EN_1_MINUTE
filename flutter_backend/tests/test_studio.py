import asyncio
import io
import json
from pathlib import Path
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
import urllib.error
import urllib.request
import wave

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import engine
import server
import numpy as np
from PIL import Image
from moviepy import AudioClip, ColorClip, VideoFileClip


class EngineTests(unittest.TestCase):
    def test_split_and_chunks(self):
        self.assertEqual(engine.split_script(' Bonjour.\n\nDeuxième scène. '), ['Bonjour.', 'Deuxième scène.'])
        self.assertEqual(engine.caption_chunks('Un deux trois quatre cinq'), ['Un deux trois', 'quatre cinq'])
        self.assertEqual(engine.image_search_plan('Abonnez-vous !')[0], None)
        self.assertNotEqual(engine.image_search_plan('améliorer la gestion')[0], engine.image_search_plan('une mine d’or')[0])

    def test_every_style_produces_vertical_frame(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'photo.jpg'; Image.new('RGB', (400,200), '#ab8541').save(path)
            for style in engine.VISUAL_STYLES:
                frame = engine.make_scene_image(path, 'Un récit du Mali', 'Découvrons le Mali', style)
                self.assertEqual(frame.shape, (1920,1080,3))

    def test_manual_padding_preserves_next_scene_audio_position(self):
        async def voice(text, path, _):
            with wave.open(str(path), 'wb') as wav:
                wav.setnchannels(1); wav.setsampwidth(2); wav.setframerate(24000)
                samples = (np.sin(2*np.pi*440*np.arange(4800)/24000)*10000).astype(np.int16)
                wav.writeframes(samples.tobytes())
        with tempfile.TemporaryDirectory() as tmp, patch.object(engine,'create_voice',voice), patch.object(engine,'make_scene_image',return_value=np.zeros((64,64,3),dtype=np.uint8)), patch.object(engine,'add_slow_zoom',side_effect=lambda clip,duration:clip):
            out = str(Path(tmp)/'output.mp4')
            engine.build_video(['Premier.', 'Second.'], ['a','b'], out, 'fr-FR-HenriNeural', lambda *_:None, 'Titre', [{'duration':1.0},{}], False)
            with VideoFileClip(out) as clip:
                self.assertGreaterEqual(clip.duration, 1.19)
                self.assertLess(np.abs(clip.audio.get_frame(.7)).max(), .015)
                # The second voice must start AFTER the first scene's silence.
                self.assertGreater(np.abs(clip.audio.get_frame(1.053)).max(), .02)

    def test_transformation_filters_and_export(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp)/'source.mp4'; output = Path(tmp)/'out.mp4'
            clip = ColorClip((96,128), color=(150,100,60), duration=.4)
            clip.write_videofile(str(source),fps=10,codec='libx264',logger=None); clip.close()
            for name in ['Aucun','Noir et blanc','Sépia','Chaud','Froid']:
                opts = server.settings({'end':.4,'format':'Original','filter':name,'text':'Mali','text_position':'Centre'},.4)
                frame = engine.transform_video(str(source),'',opts,lambda *_:None,preview_time=.1)
                self.assertEqual(frame.shape, (128,96,3))
            opts = server.settings({'end':.4,'format':'Original','speed':2},.4)
            engine.transform_video(str(source),str(output),opts,lambda *_:None)
            with VideoFileClip(str(output)) as video:
                self.assertAlmostEqual(video.duration,.2,delta=.04)
            with self.assertRaises(ValueError): server.settings({'end':5}, .4)


class ApiTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory(); cls.old_data = server.DATA
        server.DATA = Path(cls.temp.name)
        cls.http = server.ThreadingHTTPServer(('127.0.0.1',0),server.Handler)
        cls.url = f'http://127.0.0.1:{cls.http.server_port}'
        cls.thread = threading.Thread(target=cls.http.serve_forever,daemon=True); cls.thread.start()
    @classmethod
    def tearDownClass(cls):
        cls.http.shutdown(); cls.http.server_close(); cls.temp.cleanup(); server.DATA=cls.old_data
    def request(self, route, data=None, raw=None, auth=True, filename=None):
        headers = {'Authorization':'Bearer '+server.TOKEN} if auth else {}
        if filename: headers['X-Filename']=filename
        payload = raw if raw is not None else json.dumps(data).encode() if data is not None else None
        req = urllib.request.Request(self.url+route,data=payload,headers=headers)
        with urllib.request.urlopen(req, timeout=10) as res:
            return json.load(res)
    def image(self):
        b=io.BytesIO(); Image.new('RGB',(30,40),'green').save(b,'PNG')
        return self.request('/upload',raw=b.getvalue(),filename='test.png')['file']
    def test_auth_required(self):
        with self.assertRaises(urllib.error.HTTPError) as err: self.request('/health',auth=False)
        self.assertEqual(err.exception.code,401)
        self.assertIn('styles',self.request('/health'))
    def test_upload_preview_portable_and_legacy(self):
        image=self.image()
        project=dict(app='Explorons le Mali Studio',version=3,title='Mali',script='Un récit.',images=[image],scene_settings=[{'style':'Or & forêt','duration':3}])
        portable=self.request('/project/export',project)
        restored=self.request('/project/import',portable)
        self.assertNotEqual(restored['images'][0],image)
        self.assertEqual(restored['scene_settings'][0]['duration'],3)
        preview=self.request('/preview',dict(image=restored['images'][0],text='Un récit du Mali.',style='Or & forêt',chunk=1))
        self.assertTrue((server.DATA/preview['file']).is_file())
        old=self.request('/project/import',dict(app='Explorons le Mali Studio',version=1,images=['/nonexistent/image.jpg'],script='Texte conservé.'))
        self.assertEqual(old['missing_images'],[1]); self.assertEqual(old['script'],'Texte conservé.')
    def test_reject_arbitrary_file_read_and_bad_media(self):
        with self.assertRaises(urllib.error.HTTPError): self.request('/assets/../server.py')
        with self.assertRaises(urllib.error.HTTPError): self.request('/upload',raw=b'not an image',filename='image.jpg')
        with self.assertRaises(urllib.error.HTTPError): self.request('/upload',raw=b'x',filename='code.py')
    def test_render_validation_reported_as_job_error(self):
        job=self.request('/render',dict(script='Texte.',images=[]))['job']
        result={}
        for _ in range(30):
            result=self.request('/jobs/'+job)
            if result['state']=='error': break
            time.sleep(.05)
        self.assertEqual(result['state'],'error'); self.assertIn('image',result['message'])
    def test_ai_requires_configuration(self):
        with self.assertRaises(urllib.error.HTTPError): self.request('/ai',dict(topic='Mali'))

if __name__ == '__main__': unittest.main()
