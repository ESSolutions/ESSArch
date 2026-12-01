#!/bin/bash

set -e

# Dynamically locate ESSArch Search installation
export ESSARCH_SEARCH=$(python -c "import essarch_search, os; print(os.path.dirname(essarch_search.__file__))")

echo "ESSARCH_SEARCH = $ESSARCH_SEARCH"

if hostname -f > /dev/null 2>&1; then
    FQDN="`hostname -f`"
else
    FQDN="`hostname`"
fi
SiteName_essarch="essarch"
ESSARCH_URL=${ESSARCH_PUBLIC_URL="https://$SiteName_essarch.$FQDN"}
export ESSARCH_SERVER_URL=${ESSARCH_SERVER_URL=$ESSARCH_URL}
ServerName_essarch=`python -c 'import environ; env = environ.Env(); print(env.url("ESSARCH_SERVER_URL").netloc)'`

echo "ESSARCH_DIR = $ESSARCH_DIR"
if [ ! -f $ESSARCH_DIR/config/local_essarch_settings.py ]; then
    echo "Generate settings"
    essarch settings generate -q --no-overwrite
    echo "Add extra config to settings"
    cat /code/docker/templates/config/local_essarch_settings.py >> $ESSARCH_DIR/config/local_essarch_settings.py
    echo "Generate mimetypes"
    essarch mimetypes generate -q --no-overwrite
    echo "Running essarch install -q "
    mkdir -p /ESSArch/config
    essarch install -q
    mkdir -p /ESSArch/config/essarch
    ESSARCH=`python -c "import ESSArch_Core as _; print(_.__path__[0])"`
    echo "Found ESSArch in path: $ESSARCH"    
    echo "Installing SE profiles"
    python -m ESSArch_Core.install.install_sa_profiles se
    python -m ESSArch_Core.install.install_sa_profiles se SE_SA_transparent.json
    # echo "Installing NO profiles"
    # python -m ESSArch_Core.install.install_sa_profiles no
    # echo "Installing EU profiles"
    # python -m ESSArch_Core.install.install_sa_profiles eu
else
    echo "Try to apply updates to database"
    essarch upgrade --no-dry-run -y
fi

if [ ! -f $ESSARCH_DIR/config/httpd.conf ]; then
    echo "Configure apache http"
    cp /code/docker/templates/config/file_formats.xml $ESSARCH_DIR/config/file_formats.xml
    cp /code/docker/templates/config/httpd_mime.types $ESSARCH_DIR/config/httpd_mime.types
    cp /code/docker/templates/config/httpd.conf $ESSARCH_DIR/config/httpd.conf
    cp /code/docker/templates/config/httpd-essarch.conf $ESSARCH_DIR/config/httpd-essarch.conf
    cp /code/docker/templates/config/httpd-schema.conf $ESSARCH_DIR/config/httpd-schema.conf
    sed -i '/httpd-schema.conf/s/^#* *//g' $ESSARCH_DIR/config/httpd.conf
    sed -i "s;\(ServerName \)[^\]*;\1${ServerName_essarch};" $ESSARCH_DIR/config/httpd-essarch.conf
    sed -i "s;\(Redirect / https://\)[^\]*;\1${ServerName_essarch};" $ESSARCH_DIR/config/httpd-essarch.conf
    if [ ! -f $ESSARCH_DIR/config/certs/server_essarch.crt ]; then
        mkdir -p $ESSARCH_DIR/config/certs
        cd $ESSARCH_DIR/config/certs; openssl req -x509 -sha256 -days 3652 -newkey rsa:2048 -subj "/C=SE/ST=Stockholm/O=ES Solutions AB/CN=${ServerName_essarch}" -keyout server_essarch.key -out server_essarch.crt -nodes
    fi
fi

if [ ! -f $ESSARCH_DIR/config/httpd-essarch-search.conf ]; then
    echo "Configure apache http for ESSArch Search"
    mkdir -p $ESSARCH_DIR/data/essarch_search
    mkdir -p $ESSARCH_DIR/config/essarch_search
    mkdir -p $ESSARCH_DIR/log/essarch_search
    essarch-search install -q
    bash <<EOF
cat > "$ESSARCH_DIR/config/essarch_search/config.json" <<'JSON'
{
    "global": {
        "base": {
            "title": "ESSArch Search",
            "search_multiple_indexes": false
        }
    },
    "indexes": []
}
JSON
EOF
    cp /code/docker/templates/config/httpd-essarch-search.conf $ESSARCH_DIR/config/httpd-essarch-search.conf
else
    echo "Try to apply updates to database for ESSArch Search"
    essarch-search upgrade --no-dry-run -y
fi

if [ ! -f $ESSARCH_DIR/config/certs/saml2_essarch.crt ]; then
    # SAML2 Certs
    mkdir -p $ESSARCH_DIR/config/certs
    cd $ESSARCH_DIR/config/certs; openssl req -x509 -sha256 -days 3652 -newkey rsa:2048 -subj "/C=SE/ST=Stockholm/O=ES Solutions AB/CN=${ServerName_essarch}" -keyout saml2_essarch.key -out saml2_essarch.crt -nodes
    #cd $ESSARCH_DIR/config/certs; wget --no-check-certificate https://idp.domain.xyz/federationmetadata/2007-06/federationmetadata.xml -O idp_federation_metadata.xml || true
fi


if [ /var/run/apache2/apache2.pid ]; then
    rm -f /var/run/apache2/apache2.pid
fi

echo "Starting server"
apache2ctl -D FOREGROUND
