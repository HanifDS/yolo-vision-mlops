# Prometheus with the AWS scrape config baked in (ECS has no easy way to
# mount a config file, so the image carries it).
FROM prom/prometheus:v2.55.1

COPY prometheus.yml /etc/prometheus/prometheus.yml
