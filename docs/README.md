# Технічні матеріали

[Український посібник](../doc/uk.md) | [English guide](../README.md)

Локальні специфікації зберігаються окремо від документації пакета. Каталоги з матеріалами виробників виключені з Git і архіву pub.

| Каталог | Специфікація | Опис адаптера |
| --- | --- | --- |
| `protocols/json/` | PrivatBank ECR JSON 1.0.0.7 | [JSON](../doc/protocols/json/README.md) |
| `protocols/bpos/` | Ingenico ECRCommX B-POS1 3.2.3 | [B-POS1](../doc/protocols/bpos/README.md) |
| `protocols/posapi/` | Printec POSAPI 1.31 | [POSAPI](../doc/protocols/posapi/README.md) |

Код адаптерів розміщено в однойменних підкаталогах `lib/src/protocols/`. У `shared/` зібрано спільний процес для COM і зіставлення кодів стану.
