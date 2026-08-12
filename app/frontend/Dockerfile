# Static frontend served by nginx — CloudFront sits in front of this in AWS.
FROM nginx:1.27-alpine

COPY --chmod=0644 index.html app.js style.css /usr/share/nginx/html/

# Lightweight health endpoint for the ALB target group
RUN printf 'server {\n\
    listen 80;\n\
    root /usr/share/nginx/html;\n\
    location /healthz { return 200 "ok"; }\n\
    location / { try_files $uri /index.html; }\n\
}\n' > /etc/nginx/conf.d/default.conf

EXPOSE 80
