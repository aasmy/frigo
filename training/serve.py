"""Private local evaluation server. Never bind the experiment to a public interface."""
import argparse
import hmac
import json
import os
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

from peft import PeftModel

from chat import generate, load_base
from kitchen import answer
from survey import Survey, read_survey

PREVIEW = 'http://127.0.0.1:8461'


class Handler(BaseHTTPRequestHandler):
    timeout = 10

    def log_message(self, *args):
        pass

    def respond(self, status, body=None):
        self.send_response(status)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Type', 'application/json')
        if self.server.preview and self.headers.get('Origin') == PREVIEW:
            self.send_header('Access-Control-Allow-Origin', PREVIEW)
            self.send_header('Access-Control-Allow-Methods', 'POST')
            self.send_header('Access-Control-Allow-Headers', 'Content-Type, X-Frigo-Install')
        self.end_headers()
        if body:
            self.wfile.write(json.dumps(body).encode())

    def do_OPTIONS(self):
        self.respond(204)

    def do_POST(self):
        if self.path != '/v1/text':
            return self.respond(404)
        if self.server.preview:
            if (self.headers.get('Origin') != PREVIEW or
                    self.headers.get('X-Frigo-Install') != 'preview'):
                return self.respond(403)
        elif not hmac.compare_digest(self.headers.get('Authorization', '').encode(),
                                     ('Bearer ' + self.server.token).encode()):
            return self.respond(403)
        try:
            size = int(self.headers.get('Content-Length', '0'))
            if not 0 < size <= 65536 or self.headers.get_content_type() != 'application/json':
                return self.respond(400)
            data = json.loads(self.rfile.read(size))
            if not isinstance(data, dict) or data.get('format') != 'text':
                return self.respond(400)
            reply = answer(data, self.server.reply, self.server.survey)
        except (TypeError, KeyError, ValueError):
            return self.respond(422)
        except Exception:
            return self.respond(503)
        self.respond(200, {'text': reply})


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('base', type=Path)
    parser.add_argument('adapter', type=Path)
    parser.add_argument('--compact', action='store_true')
    parser.add_argument('--survey', type=Path)
    parser.add_argument('--preview', action='store_true')
    args = parser.parse_args()
    token = os.environ.get('KITCHEN_CHAT_TOKEN', '')
    if not args.preview and len(token) < 32:
        parser.error('A private service token is required.')
    survey = Survey(read_survey(args.survey)) if args.survey else None
    tokenizer, base = load_base(args.base, compact=args.compact)
    model = PeftModel.from_pretrained(base, args.adapter, is_trainable=False).eval()

    def reply(messages):
        result, complete = generate(model, tokenizer, messages, limit=160)
        if not complete:
            raise ValueError('incomplete answer')
        return result

    with HTTPServer(('127.0.0.1', 8462), Handler) as server:
        server.preview = args.preview
        server.token = token
        server.reply = reply
        server.survey = survey
        print('Private evaluation ready on port 8462', flush=True)
        server.serve_forever()


if __name__ == '__main__':
    main()
