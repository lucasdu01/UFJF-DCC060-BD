package br.ufjf.dcc060.estoque_mercearia.db;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.CommandLineRunner;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;

@Component
public class VerificaConexao implements CommandLineRunner {

    private static final Logger log = LoggerFactory.getLogger(VerificaConexao.class);

    private final JdbcTemplate jdbc;

    public VerificaConexao(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public void run(String... args) {
        Long saidas = jdbc.queryForObject("SELECT count(*) FROM saida", Long.class);
        log.info("Conectado ao banco: tabela saida com {} linhas", saidas);
    }
}