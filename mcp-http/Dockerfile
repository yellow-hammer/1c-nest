# Публичный интерфейс отделён от сети процесса EDT.
FROM nginx:stable-alpine
COPY --chmod=755 start.sh /usr/local/bin/mcp-http
COPY nginx.conf.in /etc/nginx/mcp.conf.in
RUN mkdir -p /run/mcp && chown 10001:10001 /run/mcp
USER 10001:10001
ENV MCP_SERVER_PORT=8765
EXPOSE 8765
ENTRYPOINT ["/usr/local/bin/mcp-http"]
