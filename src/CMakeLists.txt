idf_component_register(SRCS "main.c" "settings.c" "wake.c" "kb.c" "net.c" "web.c" "ha_mqtt.c" "telegram.c" "log.c"
                            "core/x8d.c"
                            "hal/h1.c" "hal/h2.c" "hal/h3.c"
                            "legacy/l1.c" "legacy/l2.c" "legacy/l3.c" "legacy/l4.c"
                            "ui/u1.c" "ui/u2.c" "ui/u3.c"
                            "util/t1.c" "util/t2.c" "util/t3.c"
                    INCLUDE_DIRS "." "core" "core/impl" "hal" "legacy" "ui" "util"
                    EMBED_TXTFILES "index.html"
                    PRIV_REQUIRES bt mbedtls json nvs_flash esp_wifi esp_netif esp_event esp_http_server
                                  esp_http_client app_update esp_timer esp_driver_gpio esp_hw_support lwip mqtt)

# some of the above *.c may be shipped as *.c.enc; run
#     node tools/obf/obf.mjs unseal --src src
# once before building (needs SOURCEKEY.md or OBF_KEY).

# record crash details for the web log
target_link_libraries(${COMPONENT_LIB} INTERFACE "-Wl,--wrap=esp_panic_handler")
