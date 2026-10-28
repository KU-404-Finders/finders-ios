#!/usr/bin/env python3
"""Idempotent local fixtures. No production account, SMTP or existing DB is used."""
import base64
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

BACKEND = Path(__file__).resolve().parents[1]
ROOT = BACKEND.parents[1]
BASE = os.getenv('FINDERS_IOS_SEED_URL', 'http://localhost:' + os.getenv('FINDERS_IOS_PORT', '18081'))
PASSWORD = 'Finders2026'
ACCOUNTS = [('ios.demo@konkuk.ac.kr', '김건우'), ('ios.neighbor@konkuk.ac.kr', '이수민')]
LOCAL_LOGIN_EMAIL = 'admin@konkuk.ac.kr'
LOCAL_LOGIN_PASSWORD = 'aaaa1234'
LOCAL_LOGIN_NAME = '관리자'


def api(path, method='GET', body=None, token=None, image=None):
    headers = {}
    if token:
        headers['Authorization'] = 'Bearer ' + token
    if image:
        boundary = 'finders-ios-' + uuid.uuid4().hex
        raw = (f'--{boundary}\r\nContent-Disposition: form-data; name="request"\r\n'
               'Content-Type: application/json\r\n\r\n').encode() + json.dumps(body, ensure_ascii=False).encode()
        raw += (f'\r\n--{boundary}\r\nContent-Disposition: form-data; name="image"; filename="{image.name}"\r\n'
                'Content-Type: image/jpeg\r\n\r\n').encode() + image.read_bytes()
        raw += f'\r\n--{boundary}--\r\n'.encode()
        headers['Content-Type'] = 'multipart/form-data; boundary=' + boundary
    elif body is not None:
        raw = json.dumps(body, ensure_ascii=False).encode()
        headers['Content-Type'] = 'application/json'
    else:
        raw = None
    request = urllib.request.Request(BASE + path, raw, headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=150) as response:
            envelope = json.load(response)
    except urllib.error.HTTPError as error:
        raise RuntimeError(f'{method} {path}: HTTP {error.code}: {error.read().decode()}') from error
    if not envelope.get('success', False):
        raise RuntimeError(f'{method} {path}: {envelope}')
    return envelope.get('data')


def ensure_account(email, name, password=PASSWORD):
    try:
        return api('/api/v1/auth/login', 'POST', {'email': email, 'password': password})['accessToken']
    except RuntimeError:
        # Only the dedicated iOS Redis receives a short-lived verification code.
        subprocess.run(['docker', 'compose', '-f', str(BACKEND / 'compose.yml'), 'exec', '-T', 'redis',
                        'redis-cli', 'SET', email, '261008', 'EX', '300'], check=True, stdout=subprocess.DEVNULL)
        api('/api/v1/auth/join', 'POST', {'email': email, 'name': name, 'password': password, 'authCode': '261008'})
        return api('/api/v1/auth/login', 'POST', {'email': email, 'password': password})['accessToken']


def provision_local_login():
    if urllib.parse.urlsplit(BASE).hostname not in ('localhost', '127.0.0.1'):
        raise SystemExit('로컬 로그인 계정은 localhost iOS 스택에만 만들 수 있습니다.')
    token = ensure_account(LOCAL_LOGIN_EMAIL, LOCAL_LOGIN_NAME, LOCAL_LOGIN_PASSWORD)
    profile = api('/api/v1/users/me', token=token)
    if profile['email'] != LOCAL_LOGIN_EMAIL:
        raise RuntimeError('로컬 로그인 계정 확인에 실패했습니다.')
    result = {'baseURL': BASE, 'email': profile['email'], 'name': profile['name'],
              'userID': profile['id'], 'loginVerified': True,
              'provisioning': 'normal signup API; no extra administrator privileges'}
    (BACKEND / '.runtime').mkdir(parents=True, exist_ok=True)
    (BACKEND / '.runtime' / 'local-login-verification.json').write_text(json.dumps(result, ensure_ascii=False, indent=2))
    print(json.dumps(result, ensure_ascii=False), flush=True)
    return profile


class LocalStomp:
    """Small RFC6455 client for a local fixture; the app uses URLSessionWebSocketTask."""
    def __init__(self, token):
        url = urllib.parse.urlsplit(BASE)
        self.sock = socket.create_connection((url.hostname, url.port or 80), timeout=15)
        self.sock.settimeout(15)
        key = base64.b64encode(os.urandom(16)).decode()
        upgrade = (f'GET /ws/chat HTTP/1.1\r\nHost: {url.netloc}\r\nUpgrade: websocket\r\n'
                   f'Connection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n'
                   f'Sec-WebSocket-Protocol: v12.stomp\r\nOrigin: {BASE}\r\n\r\n')
        self.sock.sendall(upgrade.encode())
        header = b''
        while not header.endswith(b'\r\n\r\n'):
            header += self.take(1)
        if b' 101 ' not in header.split(b'\r\n', 1)[0]:
            raise RuntimeError('WebSocket upgrade failed: ' + header.decode())
        self.send(f'CONNECT\naccept-version:1.2\nhost:localhost\nAuthorization:Bearer {token}\nheart-beat:0,0\n\n\0')
        if not self.receive().startswith('CONNECTED'):
            raise RuntimeError('STOMP connection failed')

    def take(self, size):
        data = b''
        while len(data) < size:
            part = self.sock.recv(size - len(data))
            if not part:
                raise RuntimeError('WebSocket closed unexpectedly')
            data += part
        return data

    def send(self, content):
        payload = content.encode()
        mask = os.urandom(4)
        size = len(payload)
        header = bytes([0x81, 0x80 | size]) if size < 126 else bytes([0x81, 0xFE]) + struct.pack('!H', size)
        self.sock.sendall(header + mask + bytes(value ^ mask[index % 4] for index, value in enumerate(payload)))

    def receive(self):
        first, second = self.take(2)
        size = second & 127
        if size == 126:
            size = struct.unpack('!H', self.take(2))[0]
        elif size == 127:
            size = struct.unpack('!Q', self.take(8))[0]
        mask = self.take(4) if second & 128 else None
        data = self.take(size)
        if mask:
            data = bytes(value ^ mask[index % 4] for index, value in enumerate(data))
        if first & 15 == 8:
            raise RuntimeError('WebSocket closed')
        return data.decode()

    def message(self, room_id, content):
        body = json.dumps({'content': content}, ensure_ascii=False)
        self.send(f'SEND\ndestination:/app/chat/rooms/{room_id}/messages\ncontent-type:application/json\n'
                  f'content-length:{len(body.encode())}\n\n{body}\0')

    def close(self):
        try:
            self.send('DISCONNECT\n\n\0')
        finally:
            self.sock.close()


def seed():
    if urllib.parse.urlsplit(BASE).hostname not in ('localhost', '127.0.0.1'):
        raise SystemExit('데모 데이터는 localhost iOS 스택에만 넣을 수 있습니다.')
    provision_local_login()
    tokens = [ensure_account(*account) for account in ACCOUNTS]
    fixtures = [
        ('lost', 0, '도서관에서 에어팟 프로를 잃어버렸어요', '이어폰', '파란색 NYC 케이스를 씌운 에어팟 프로입니다. 상허기념도서관에서 공부하다가 두고 온 것 같아요. 보신 분은 채팅 부탁드려요.', '상허기념도서관', 2, 'airpot_1.JPG'),
        ('found', 1, '파란 케이스 에어팟, 주인을 찾아요', '이어폰', '상허기념도서관 2층 책상에서 파란색 NYC 실리콘 케이스가 있는 에어팟 프로를 주웠습니다. 안전하게 보관하고 있어요.', '상허기념도서관', 2, 'airpot_2.JPG'),
        ('lost', 0, '공학관 로지텍 마우스 찾습니다', '마우스', '회색 로지텍 무선 마우스를 공학관 2층 강의실에 두고 왔어요. 바닥에 작은 스티커가 있습니다.', '공학관', 2, 'mouse_1.JPG'),
        ('found', 1, '공학관에서 무선 마우스를 주웠어요', '마우스', '공학관 2층 복도에서 회색 로지텍 마우스를 발견했습니다. 채팅으로 특징을 알려 주시면 돌려드릴게요.', '공학관', 2, 'mouse_2.JPG'),
        ('lost', 1, '학생회관에 텀블러 두고 왔어요', '텀블러', '학생회관 1층 식당에서 텀블러를 잃어버렸습니다. 사진과 같은 모양이고 자주 쓰던 물건이라 꼭 찾고 싶어요.', '학생회관', 1, 'tumbler_1.JPG'),
        ('found', 0, '학생회관 텀블러 보관 중입니다', '텀블러', '학생회관 1층 식당 테이블에 있던 텀블러를 보관하고 있습니다. 주인분은 편하게 채팅 주세요.', '학생회관', 1, 'tumbler_2.JPG'),
    ]
    created = []
    for kind, owner, title, category, content, building, floor, filename in fixtures:
        path = f'/api/v1/{kind}-items'
        existing = next((item for item in api(path) if item['title'] == title), None)
        if existing:
            created.append({'type': kind.upper(), 'id': existing['id'], 'title': title})
            continue
        body = {'title': title, 'kind': category, 'content': content}
        if kind == 'found':
            body['location'] = {'type': 'INDOOR', 'buildingName': building, 'floor': floor}
        else:
            body.update(indoorSpots=[{'buildingName': building, 'floor': floor}], outdoorPoints=[])
        image = ROOT / 'experiments' / 'Image Test' / filename
        if not image.exists():
            raise RuntimeError(f'기존 프로젝트의 데모 사진이 없습니다: {image}')
        item = api(path, 'POST', body, tokens[owner], image)
        created.append({'type': kind.upper(), 'id': item['id'], 'title': title})
        print(f'등록: {kind} #{item["id"]} {title}', flush=True)
    peer = api('/api/v1/users/me', token=tokens[1])
    peer_id = peer.get('id', peer.get('userId'))
    room = api('/api/v1/chat/rooms', 'POST', {'recipientId': peer_id}, tokens[0])
    history = api(f'/api/v1/chat/rooms/{room["id"]}/messages', token=tokens[0])
    if not history:
        socket_client = LocalStomp(tokens[1])
        socket_client.message(room['id'], '안녕하세요! 도서관에서 주운 에어팟이 올려 주신 사진과 비슷해요. 파란 NYC 케이스가 맞나요?')
        for _ in range(20):
            history = api(f'/api/v1/chat/rooms/{room["id"]}/messages', token=tokens[0])
            if history:
                break
            time.sleep(0.25)
        socket_client.close()
        if not history:
            raise RuntimeError('채팅 샘플 메시지가 저장되지 않았습니다.')
    result = {'baseURL': BASE, 'accounts': [LOCAL_LOGIN_EMAIL] + [account[0] for account in ACCOUNTS], 'items': created,
              'chatRoomID': room['id'], 'chatMessageCount': len(history)}
    (BACKEND / '.runtime' / 'seed-result.json').write_text(json.dumps(result, ensure_ascii=False, indent=2))
    print(f'데모 준비 완료: 게시글 {len(created)}개 / 채팅방 #{room["id"]}', flush=True)
    print(f'로컬 로그인: {LOCAL_LOGIN_EMAIL} / {LOCAL_LOGIN_PASSWORD} (이 컴퓨터의 개발 DB 전용)')


if __name__ == '__main__':
    if sys.argv[1:] == ['--local-login-only']:
        provision_local_login()
    elif not sys.argv[1:]:
        seed()
    else:
        raise SystemExit('사용법: seed.py [--local-login-only]')
