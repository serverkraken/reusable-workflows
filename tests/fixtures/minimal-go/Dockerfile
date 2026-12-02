FROM golang:1.27-alpine AS builder
WORKDIR /src
COPY main.go .
RUN go build -o /out/app main.go

FROM alpine:3.24
# Sicherheitsfixes aus dem apk-Repo, bevor das Basis-Image neu gebaut ist: Das Fixture soll für
# assert-trivy-image-clean sauber bleiben (2026-12-02: busybox, OpenSSL in alpine 3.24.4).
RUN apk upgrade --no-cache
COPY --from=builder /out/app /usr/local/bin/app
# Non-root at runtime (Trivy DS-0002).
USER 65532:65532
ENTRYPOINT ["/usr/local/bin/app"]
