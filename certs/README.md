# Сертификаты Минцифры (Russian Trusted)

`iss.moex.com` подписан цепочкой, которая заканчивается корневым сертификатом
«Russian Trusted Root CA». В стандартном хранилище Debian этого корня нет, поэтому
HTTPS-запрос из контейнера падает с `UntrustedRoot`, хотя на macOS-хосте тот же
запрос работает — там корень лежит в системном keychain.

Эти файлы добавляются в системное хранилище образа на стадии `base` в `Dockerfile`,
так что сертификаты доступны всем HTTP-клиентам внутри контейнера.

## Файлы

| Файл | Subject | Серийный номер | Срок действия | SHA-256 отпечаток сертификата |
| --- | --- | --- | --- | --- |
| `russian_trusted_root_ca.crt` | `CN=Russian Trusted Root CA` | `1000` | 2022-03-01 — 2032-02-27 | `D2:6D:2D:02:31:B7:C3:9F:92:CC:73:85:12:BA:54:10:35:19:E4:40:5D:68:B5:BD:70:3E:97:88:CA:8E:CF:31` |
| `russian_trusted_sub_ca_2024.crt` | `CN=Russian Trusted Sub CA` | `1005` | 2024-07-15 — 2029-07-19 | `21:55:78:50:36:C9:00:DB:B5:F1:BB:2A:15:69:C8:0C:55:59:5B:D6:BF:94:86:7A:29:BB:DD:BC:7D:88:A3:F2` |
| `russian_trusted_sub_ca_2022.crt` | `CN=Russian Trusted Sub CA` | `1002` | 2022-03-02 — 2027-03-06 | `BB:BD:E2:10:3E:79:0B:99:9E:C6:2B:D0:3C:F6:25:A5:A2:E7:C3:16:E1:0A:FE:6A:49:0E:ED:EA:D8:B3:FD:9B` |

Источники (официальные, gu-st.ru):

- <https://gu-st.ru/content/lending/russian_trusted_root_ca_pem.crt>
- <https://gu-st.ru/content/lending/russian_trusted_sub_ca_2024_pem.crt>
- <https://gu-st.ru/content/lending/russian_trusted_sub_ca_pem.crt>

Два выпускающих сертификата нужны потому, что не все сайты успели перейти на новый:
MOEX уже работает через 2024-й, а старый 2022-й нужен сайтам, которые ещё цепляются
к нему и не отдают промежуточный сертификат в рукопожатии. После 2027-03-06
(истечение срока) файл `russian_trusted_sub_ca_2022.crt` и его `COPY` в `Dockerfile`
можно удалить.

## Переводы строк

Файлы с gu-st.ru приходят с CRLF и без перевода строки в конце. Для бандла это не
смертельно: `update-ca-certificates` дописывает недостающий перевод строки сам
(`sed -e '$a\'` в скрипте, иначе соседние сертификаты склеились бы в одну строку).
В репозитории файлы всё равно нормализованы — LF и завершающий `\n`, — чтобы diff
при обновлении не переписывал файл целиком из-за смены переводов строк.

При обновлении нормализуйте скачанный файл той же командой:

```sh
perl -0777 -pe 's/\r\n/\n/g; s/\n*$/\n/' downloaded.crt > certs/russian_trusted_root_ca.crt
```

## Как обновить сертификат

1. Скачать файл с gu-st.ru (ссылки выше).
2. Сверить отпечаток — именно отпечаток сертификата, а не хеш файла: хеш зависит
   от переводов строк и у скачанного файла будет другим.

   ```sh
   openssl x509 -in downloaded.crt -noout -fingerprint -sha256
   ```

3. Нормализовать переводы строк (см. выше) и положить файл в `certs/` под тем же именем.
4. Пересобрать образ и пересоздать контейнер:

   ```sh
   podman-compose build
   podman-compose up -d --force-recreate
   ```

5. Проверить (см. следующий раздел).

## Проверка

Сборка сама падает, если хоть один файл не попал в бандл: в `RUN` после
`update-ca-certificates` количество `subject=... Russian Trusted` в собранном
бандле сравнивается с количеством `*.crt` в каталоге.

Что доверие работает, видно по трём проверкам:

```sh
# 1. Цепочка проверяется внутри контейнера
podman exec <container> sh -c \
  'openssl s_client -connect iss.moex.com:443 -verify_return_error </dev/null 2>/dev/null | grep "Verify return code"'
# Verify return code: 0 (ok)

# 2. Сертификаты лежат в бандле
podman exec <container> sh -c \
  'openssl crl2pkcs7 -nocrl -certfile /etc/ssl/certs/ca-certificates.crt | openssl pkcs7 -print_certs -noout | grep -c "^subject=.*Russian Trusted"'
# 3

# 3. Приложение отвечает данными, а не 500
curl -s 'http://localhost:8180/api/Bonds/history/boards/TQOB/securities/SU26238RMFS4?limit=5&from=2024-01-01' | head -c 300
```

Если первый пункт даёт `Verify return code: 19 (certificate verify failed)`,
сертификаты не попали в образ — проверьте, что файлы лежат в `certs/` с расширением
`.crt`, и пересоберите образ: перезапуск контейнера новые файлы не подхватывает.
