# Бэкенд учебных проектов

## Локальный запуск

Из корня репозитория выполните `docker compose up --build`. API будет доступен на `http://localhost:8080`. Сервер применяет SQL-миграции при старте. Данные PostgreSQL сохраняются между запусками в томе Compose.

Для запуска с уже работающей PostgreSQL перейдите в `backend/`, задайте `DATABASE_URL` и выполните `go run ./cmd/api`. Переменная `HTTP_ADDR` задаёт адрес HTTP-сервера, по умолчанию `:8080`.

## API аккаунтов

| Метод | Путь | Назначение |
|---|---|---|
| POST | `/api/v1/auth/check-contact` | Проверить имя, фамилию и доступность почты или телефона |
| POST | `/api/v1/auth/register` | Создать аккаунт и выдать токен сессии |
| POST | `/api/v1/auth/login` | Войти по контакту и паролю, получить новый токен |
| GET | `/api/v1/auth/me` | Получить профиль по заголовку `Authorization: Bearer <токен>` |
| POST | `/api/v1/auth/logout` | Завершить текущую сессию |

Токен сессии действует 30 дней. Схемы запросов, ответов и ошибок приведены в [OpenAPI](backend/openapi.yaml).

## Структура

`backend/cmd/api` запускает сервер. Обработчики в `internal/httpapi` принимают HTTP-запросы, сервис в `internal/accounts` проверяет правила регистрации и входа, а `internal/postgres` выполняет SQL. Версии схемы БД хранятся в `backend/migrations`. Папка `frontend/` зарезервирована для SwiftUI.

## Проверки

В `backend/` выполните `go test -race ./...`. Для интеграционных тестов задайте `TEST_DATABASE_URL` с адресом тестовой БД PostgreSQL. GitHub Actions поднимает БД и запускает проверку форматирования, `go vet`, тесты и сборку при push и pull request.
