import argparse
import csv
import json
import os
import queue
import sys
import threading
import uuid
from concurrent.futures import Future, ThreadPoolExecutor

IMAGE_EXTENSIONS = {'.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp', '.jfif', '.tif', '.tiff', '.avif'}
VIDEO_EXTENSIONS = {'.mp4', '.mkv', '.avi', '.mov', '.wmv', '.webm', '.m4v'}

def media_quality(path):
    try:
        import cv2
        capture = cv2.VideoCapture(path)
        width = int(capture.get(cv2.CAP_PROP_FRAME_WIDTH) or 0)
        height = int(capture.get(cv2.CAP_PROP_FRAME_HEIGHT) or 0)
        capture.release()
        if not width or not height:
            image = cv2.imread(path)
            if image is not None:
                height, width = image.shape[:2]
        if not width or not height:
            return 'Unknown'
        label = 'SD'
        if height >= 2160: label = '4K'
        elif height >= 1440: label = '2K / 1440p'
        elif height >= 1080: label = '1080p / Full HD'
        elif height >= 720: label = '720p / HD'
        elif height >= 480: label = '480p'
        return f'{label} ({width}x{height})'
    except Exception:
        return 'Unknown'

class Engine:
    """Runs the AI model on the graphics card and the processor at the same time.

    Every picture or video frame goes into one shared queue. The graphics card
    and the processor each take the next item as soon as they are free, so the
    faster one automatically does more of the work.
    """

    SIZE = 320

    def __init__(self, use_gpu=True):
        import numpy as np
        import nudenet
        import nudenet.nudenet as nudenet_module
        import onnxruntime as ort
        self.np = np
        self.ort = ort
        self.labels = getattr(nudenet_module, '__labels')
        self.model = os.path.join(os.path.dirname(nudenet.__file__), '320n.onnx')
        self.counts = {'gpu': 0, 'cpu': 0}
        self.gpu_note = ''
        # The size limit stops long videos from filling up memory.
        self.jobs = queue.Queue(maxsize=32)

        cores = os.cpu_count() or 2
        cpu = self._cpu_session(max(1, cores // 2))
        self.input_name = cpu.get_inputs()[0].name
        gpu = self._gpu_session(cpu) if use_gpu else None
        self.gpu_ready = gpu is not None
        self.threads = []
        for kind, session in (('gpu', gpu), ('cpu', cpu)):
            if session is not None:
                thread = threading.Thread(target=self._work, args=(kind, session), daemon=True)
                thread.start()
                self.threads.append(thread)

    def _cpu_session(self, threads):
        options = self.ort.SessionOptions()
        options.intra_op_num_threads = threads
        # Do not burn processor time while waiting; video decoding needs it.
        options.add_session_config_entry('session.intra_op.allow_spinning', '0')
        return self.ort.InferenceSession(self.model, options, providers=['CPUExecutionProvider'])

    def _gpu_session(self, cpu):
        if 'DmlExecutionProvider' not in self.ort.get_available_providers():
            self.gpu_note = 'Graphics card support is not installed. Run Setup-GPU.bat.'
            return None
        try:
            # On laptops with two graphics chips, the first choice picks the faster
            # one. Older Windows 10 versions only support the second choice.
            for choice in ({'performance_preference': 'high_performance'}, {'device_id': 0}):
                session = self._try_gpu(choice)
                if session is not None:
                    break
            else:
                raise RuntimeError('the graphics card could not be opened')
            # Some drivers return wrong numbers. Only trust a card that agrees
            # with the processor, otherwise content could be missed.
            np = self.np
            sample = np.random.default_rng(0).random((1, 3, self.SIZE, self.SIZE), dtype=np.float32)
            expected = cpu.run(None, {self.input_name: sample})[0]
            actual = session.run(None, {self.input_name: sample})[0]
            if not (np.allclose(expected[:, 4:], actual[:, 4:], atol=0.02)
                    and np.allclose(expected[:, :4], actual[:, :4], atol=2.0)):
                raise RuntimeError('the graphics card gave wrong results')
            return session
        except Exception as exc:
            self.gpu_note = 'Graphics card not used: ' + str(exc)
            return None

    def _try_gpu(self, choice):
        options = self.ort.SessionOptions()
        options.enable_mem_pattern = False  # required by DirectML
        options.execution_mode = self.ort.ExecutionMode.ORT_SEQUENTIAL
        try:
            session = self.ort.InferenceSession(self.model, options, providers=[
                ('DmlExecutionProvider', choice), 'CPUExecutionProvider'])
        except Exception:
            return None
        # The library quietly switches to the processor when a card fails to open.
        return session if session.get_providers()[0] == 'DmlExecutionProvider' else None

    def _work(self, kind, session):
        while True:
            job = self.jobs.get()
            if job is None:
                return
            blob, future = job
            try:
                output = session.run(None, {self.input_name: blob})[0]
            except Exception as exc:
                if kind == 'gpu':
                    # Hand the item to the processor and carry on without the card.
                    self.gpu_note = 'Graphics card stopped during the scan: ' + str(exc)
                    self.jobs.put(job)
                    return
                future.set_exception(exc)
                continue
            self.counts[kind] += 1
            future.set_result(output)

    def submit(self, image):
        """Queue one picture. Returns a function that waits for its detections."""
        import cv2
        height, width = image.shape[:2]
        side = max(height, width)
        padded = cv2.copyMakeBorder(image, 0, side - height, 0, side - width, cv2.BORDER_CONSTANT)
        # NudeNet's own loader ends up giving the model BGR colour, so no swap here.
        blob = cv2.dnn.blobFromImage(padded, 1 / 255.0, (self.SIZE, self.SIZE),
                                     (0, 0, 0), swapRB=False, crop=False)
        future = Future()
        self.jobs.put((blob, future))
        return lambda: self._detections(future.result(), width, height)

    def _detections(self, output, width, height):
        import cv2
        np = self.np
        rows = output[0].T
        best = rows[:, 4:].max(axis=1)
        rows, best = rows[best >= 0.2], best[best >= 0.2]
        if not len(rows):
            return []
        classes = rows[:, 4:].argmax(axis=1)
        scale = max(width, height) / self.SIZE
        w, h = rows[:, 2] * scale, rows[:, 3] * scale
        x = np.clip(rows[:, 0] * scale - w / 2, 0, width)
        y = np.clip(rows[:, 1] * scale - h / 2, 0, height)
        boxes = np.stack([x, y, np.minimum(w, width - x), np.minimum(h, height - y)], axis=1)
        keep = cv2.dnn.NMSBoxes(boxes.tolist(), best.tolist(), 0.25, 0.45)
        return [{'class': self.labels[classes[i]], 'score': float(best[i])} for i in keep]

    def close(self):
        for thread in self.threads:
            if thread.is_alive():
                self.jobs.put(None)
        for thread in self.threads:
            thread.join(timeout=10)

def explicit_score(detections, explicit_words):
    explicit = [item for item in detections
                if any(word in item['class'].lower() for word in explicit_words)]
    score = max((item['score'] for item in explicit), default=0.0)
    labels = sorted({item['class'] for item in explicit})
    return score, labels

def score_image(engine, path, explicit_words):
    import cv2
    import numpy as np
    # Reading the bytes first also works for file names in any language.
    image = cv2.imdecode(np.fromfile(path, dtype=np.uint8), cv2.IMREAD_COLOR)
    if image is None:
        raise ValueError('unreadable image')
    return explicit_score(engine.submit(image)(), explicit_words)

def score_video(engine, path, explicit_words, preview_dir=None, preview_stem='video', sample_count_limit=20, performance_mode=False):
    import cv2
    capture = cv2.VideoCapture(path)
    if not capture.isOpened():
        capture.release()
        raise ValueError('unreadable video')
    frame_count = int(capture.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
    sample_count = min(sample_count_limit, max(1, frame_count))
    positions = [int(i * max(frame_count - 1, 0) / max(sample_count - 1, 1)) for i in range(sample_count)]
    pending = []
    if preview_dir:
        os.makedirs(preview_dir, exist_ok=True)
    try:
        for position in positions:
            capture.set(cv2.CAP_PROP_POS_FRAMES, position)
            ok, frame = capture.read()
            if not ok:
                continue
            if performance_mode:
                frame = cv2.resize(frame, (640, int(frame.shape[0] * 640 / frame.shape[1])))
            encoded = cv2.imencode('.jpg', frame)[1]
            frame_path = None
            if preview_dir:
                frame_path = os.path.join(preview_dir, f'{preview_stem}.frame{len(pending)+1:02d}.jpg')
                encoded.tofile(frame_path)
            # Do not wait here: the next frame is read while the AI is working.
            pending.append((position, frame_path, engine.submit(cv2.imdecode(encoded, cv2.IMREAD_COLOR))))
    finally:
        capture.release()
    if not pending:
        raise ValueError('no readable frames')
    best_score, best_labels, best_frame = 0.0, [], 0
    scored_paths = []
    for position, frame_path, result in pending:
        score, labels = explicit_score(result(), explicit_words)
        if score > best_score:
            best_score, best_labels, best_frame = score, labels, position
        if frame_path:
            scored_paths.append((score, frame_path))
    frame_paths = [p for _, p in sorted(scored_paths, key=lambda item: item[0], reverse=True)]
    return best_score, best_labels, best_frame, frame_paths

def scan_file(engine, path, extension, explicit_words, args):
    """Returns a report row, or None when the file is below the threshold."""
    if extension in VIDEO_EXTENSIONS:
        # A unique name keeps same-named videos in different folders apart.
        unsafe, labels, frame, frame_paths = score_video(
            engine, path, explicit_words, args.preview_dir, uuid.uuid4().hex, args.samples, args.performance)
        reason = 'Visual AI video frame ' + str(frame) + ': ' + (', '.join(labels) if labels else 'likely adult content')
    else:
        unsafe, labels = score_image(engine, path, explicit_words)
        reason = 'Visual AI: ' + (', '.join(labels) if labels else 'likely adult content')
        frame_paths = [path]
    if unsafe < args.threshold:
        for frame_path in frame_paths if extension in VIDEO_EXTENSIONS else []:
            os.unlink(frame_path)
        return None
    return {
        'File': os.path.basename(path),
        'Location': path,
        'Type': extension,
        'Size': str(os.path.getsize(path)),
        'Quality': media_quality(path),
        'Confidence': f'{unsafe:.1%}',
        'Reason': reason,
        'Preview': '|'.join(frame_paths)
    }

def split_list(text):
    return [item.strip().lower() for item in text.split(',') if item.strip()]

def is_ignored_folder(path, ignored):
    """An entry is a folder name, or a full path such as D:\\Photos\\Work."""
    return (os.path.basename(path).lower() in ignored
            or os.path.abspath(path).lower() in ignored)

def find_files(root, ignored_folders, ignored_extensions):
    """Yields (path, extension), skipping what the user chose to ignore."""
    top = os.path.abspath(root).lower()
    # The chosen folder itself is only skipped when a full path covers it.
    if any(os.sep in entry and (top + os.sep).startswith(entry + os.sep) for entry in ignored_folders):
        return
    for base, folders, names in os.walk(root):
        # Changing the list in place stops os.walk from entering these folders.
        folders[:] = [name for name in folders
                      if not is_ignored_folder(os.path.join(base, name), ignored_folders)]
        for name in names:
            extension = os.path.splitext(name)[1].lower()
            if extension not in ignored_extensions:
                yield os.path.join(base, name), extension

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--root', default='')
    parser.add_argument('--output', default='')
    parser.add_argument('--threshold', type=float, default=0.50)
    parser.add_argument('--preview-dir', required=False, default='')
    parser.add_argument('--samples', type=int, default=20)
    parser.add_argument('--performance', action='store_true')
    parser.add_argument('--media', choices=['both', 'images', 'videos'], default='both')
    parser.add_argument('--ignore-folders', default='', help='comma-separated folder names or full paths to skip')
    parser.add_argument('--ignore-extensions', default='', help='comma-separated extensions to skip, such as .gif,.webp')
    parser.add_argument('--cpu-only', action='store_true', help='do not use the graphics card')
    parser.add_argument('--check', action='store_true', help='test the graphics card and exit')
    args = parser.parse_args()
    if not args.check and not (args.root and args.output):
        parser.error('--root and --output are required')

    try:
        engine = Engine(use_gpu=not args.cpu_only)
    except Exception as exc:
        print('NudeNet visual detector is not available. Run Setup-VisualScan.bat first.', file=sys.stderr)
        print(str(exc), file=sys.stderr)
        return 2

    if args.check:
        engine.close()
        if engine.gpu_ready:
            print('Graphics card: READY. Scans will use the graphics card and processor together.')
            return 0
        print('Graphics card: NOT READY. ' + engine.gpu_note)
        print('Scans will still work, using the processor only.')
        return 1

    explicit_words = ('anus', 'buttocks', 'genitalia', 'breast')
    # Pictures and videos are opened in parallel so the AI is never left waiting.
    # Few videos at once, because each open 4K video needs a lot of memory.
    image_pool = ThreadPoolExecutor(max_workers=min(8, max(2, os.cpu_count() or 2)))
    video_pool = ThreadPoolExecutor(max_workers=2)
    tasks = []
    for path, extension in find_files(args.root, split_list(args.ignore_folders), split_list(args.ignore_extensions)):
        if extension in IMAGE_EXTENSIONS and args.media != 'videos':
            pool = image_pool
        elif extension in VIDEO_EXTENSIONS and args.media != 'images':
            pool = video_pool
        else:
            continue
        tasks.append(pool.submit(scan_file, engine, path, extension, explicit_words, args))

    rows = []
    unreadable = 0
    for task in tasks:
        try:
            row = task.result()
        except Exception:
            # A corrupt or unsupported file should not stop the whole scan.
            unreadable += 1
            continue
        if row:
            rows.append(row)
    image_pool.shutdown()
    video_pool.shutdown()
    engine.close()

    with open(args.output, 'w', newline='', encoding='utf-8-sig') as handle:
        writer = csv.DictWriter(handle, fieldnames=['File', 'Location', 'Type', 'Size', 'Quality', 'Confidence', 'Reason', 'Preview'])
        writer.writeheader()
        writer.writerows(rows)
    with open(args.output + '.info.json', 'w', encoding='ascii') as handle:
        json.dump({'gpu': engine.counts['gpu'], 'cpu': engine.counts['cpu'],
                   'unreadable': unreadable, 'gpu_note': engine.gpu_note}, handle)
    return 0

if __name__ == '__main__':
    raise SystemExit(main())
