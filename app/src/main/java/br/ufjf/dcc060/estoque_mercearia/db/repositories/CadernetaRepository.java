package br.ufjf.dcc060.estoque_mercearia.db.repositories;

import br.ufjf.dcc060.estoque_mercearia.models.SaldoCaderneta;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.util.List;

@Repository
public class CadernetaRepository {

    private final JdbcTemplate jdbc;

    public CadernetaRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public List<SaldoCaderneta> buscarPorNome(String nome) {
        String sql = """
                SELECT cliente, telefone, limite_credito, total_debitos,
                       total_pagamentos, saldo_devedor, acima_do_limite
                  FROM vw_saldo_caderneta
                 WHERE cliente ILIKE ?
                 ORDER BY cliente
                """;

        return jdbc.query(sql,
                (rs, numLinha) -> new SaldoCaderneta(
                        rs.getString("cliente"),
                        rs.getString("telefone"),
                        rs.getBigDecimal("limite_credito"),
                        rs.getBigDecimal("total_debitos"),
                        rs.getBigDecimal("total_pagamentos"),
                        rs.getBigDecimal("saldo_devedor"),
                        rs.getBoolean("acima_do_limite")),
                "%" + nome + "%");
    }
}