FROM golang:1.23-alpine AS build
WORKDIR /src
COPY go.mod ./
COPY main.go ./
RUN go build -trimpath -ldflags="-s -w" -o /wallet-server .

FROM alpine:3.20
RUN apk add --no-cache ca-certificates
COPY --from=build /wallet-server /wallet-server
EXPOSE 8080
VOLUME ["/data"]
ENV AGYSHA_WALLET_DB=/data/agysha-wallet.json
USER 65534:65534
ENTRYPOINT ["/wallet-server"]
