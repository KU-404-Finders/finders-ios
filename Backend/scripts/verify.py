#!/usr/bin/env python3
"""Read-focused integration verification of the real iOS Docker API."""
import datetime
import json
import time
import urllib.request
from seed import ACCOUNTS, BACKEND, BASE, PASSWORD, LOCAL_LOGIN_EMAIL, LOCAL_LOGIN_PASSWORD, LocalStomp, api


def verify():
    report = {'verifiedAt': datetime.datetime.now(datetime.timezone.utc).isoformat(), 'baseURL': BASE}
    with urllib.request.urlopen(BASE + '/actuator/health', timeout=10) as response:
        report['serverHealth'] = json.load(response)['status']
    assert report['serverHealth'] == 'UP'
    token = api('/api/v1/auth/login', 'POST', {'email': ACCOUNTS[0][0], 'password': PASSWORD})['accessToken']
    profile = api('/api/v1/users/me', token=token)
    assert profile['email'] == ACCOUNTS[0][0]
    report['profile'] = {'email': profile['email'], 'name': profile['name']}
    local_token = api('/api/v1/auth/login', 'POST', {'email': LOCAL_LOGIN_EMAIL, 'password': LOCAL_LOGIN_PASSWORD})['accessToken']
    local_profile = api('/api/v1/users/me', token=local_token)
    assert local_profile['email'] == LOCAL_LOGIN_EMAIL
    report['requestedLocalLogin'] = {'email': local_profile['email'], 'name': local_profile['name'], 'verified': True}
    report['items'] = {}
    for kind in ('lost', 'found'):
        posts = api(f'/api/v1/{kind}-items')
        assert len(posts) >= 3, f'{kind}: expected demo posts'
        for post in posts:
            detail = api(f'/api/v1/{kind}-items/{post["id"]}')
            assert detail['title']
            if detail.get('imageUrl'):
                with urllib.request.urlopen(detail['imageUrl'], timeout=10) as image:
                    assert image.headers['Content-Type'].startswith('image/')
        report['items'][kind] = {'count': len(posts), 'allDetailsAndAvailableImagesAccessible': True}
    report['matches'] = {}
    for kind in ('lost', 'found'):
        result = api(f'/api/v1/{kind}-items/1/matches')
        deadline = time.monotonic() + 60
        while result['status'] == 'CALCULATING' and time.monotonic() < deadline:
            time.sleep(1)
            result = api(f'/api/v1/{kind}-items/1/matches')
        assert result['status'] == 'COMPLETED', result
        assert result['matches'], 'Expected a matching pair from seeded fixtures'
        report['matches'][kind] = {'status': result['status'], 'count': len(result['matches']),
                                  'first': result['matches'][0]}
    rooms = api('/api/v1/chat/rooms', token=token)
    assert rooms
    history = api(f'/api/v1/chat/rooms/{rooms[0]["id"]}/messages', token=token)
    assert history
    stomp = LocalStomp(token)
    stomp.close()
    report['chat'] = {'roomCount': len(rooms), 'messageCount': len(history), 'authenticatedSTOMPConnect': True}
    (BACKEND / '.runtime' / 'verification.json').write_text(json.dumps(report, ensure_ascii=False, indent=2))
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    verify()
