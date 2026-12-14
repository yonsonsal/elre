package uy.gub.montevideo.gis.geomvd.geoserverext.security;

import org.geoserver.config.util.XStreamPersister;
import org.geoserver.security.GeoServerSecurityProvider;
import org.geoserver.security.config.SecurityNamedServiceConfig;
import org.geoserver.security.filter.GeoServerSecurityFilter;
import org.springframework.stereotype.Component;

/**
 * Registra el filtro "oidc-bearer" en GeoServer - mismo mecanismo que usan los filtros nativos
 * (ver J2eeSecurityProvider como referencia real, decompilada antes de escribir esto).
 * @Component: lo recoge el component-scan ya declarado en applicationContext.xml, no hace falta
 * un <bean> explicito.
 */
@Component
public class BearerJwtAuthProvider extends GeoServerSecurityProvider {

    @Override
    public void configure(XStreamPersister xp) {
        super.configure(xp);
        // allowTypes es obligatorio ademas de alias: SecureXStream de GeoServer solo confia por
        // default en paquetes org.geoserver.*/org.geotools.* - una clase fuera de esos paquetes
        // (la nuestra es uy.gub.montevideo.*) necesita permiso explicito o falla con
        // "Unauthorized class found" aunque el alias este bien puesto (confirmado en vivo).
        xp.getXStream().allowTypes(new Class[] { BearerJwtAuthenticationFilterConfig.class });
        xp.getXStream().alias("bearerJwtAuthentication", BearerJwtAuthenticationFilterConfig.class);
    }

    @Override
    public Class<? extends GeoServerSecurityFilter> getFilterClass() {
        return BearerJwtAuthenticationFilter.class;
    }

    @Override
    public GeoServerSecurityFilter createFilter(SecurityNamedServiceConfig config) {
        return new BearerJwtAuthenticationFilter();
    }
}
