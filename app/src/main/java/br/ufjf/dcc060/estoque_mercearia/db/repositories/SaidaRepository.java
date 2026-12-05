package br.ufjf.dcc060.estoque_mercearia.db.repositories;

import br.ufjf.dcc060.estoque_mercearia.models.FuncionarioOpcao;
import br.ufjf.dcc060.estoque_mercearia.models.LoteDisponivel;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;

@Repository
public class SaidaRepository {

    private final JdbcTemplate jdbc;

    public SaidaRepository(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /**
     * Lotes com saldo dos produtos cujo nome contém o texto digitado.
     */
    public List<LoteDisponivel> buscarLotesPorProduto(String nomeProduto) {
        String sql = """
                SELECT l.id_lote, p.nome AS produto, l.data_validade, l.quantidade_atual,
                       COALESCE(l.data_validade < CURRENT_DATE, false) AS vencido
                  FROM lote l
                 INNER JOIN produto p ON (p.id_produto = l.id_produto)
                 WHERE p.nome ILIKE ?
                   AND l.quantidade_atual > 0
                 ORDER BY p.nome, l.data_validade NULLS LAST, l.id_lote
                """;

        return jdbc.query(sql,
                (rs, numLinha) -> new LoteDisponivel(
                        rs.getInt("id_lote"),
                        rs.getString("produto"),
                        rs.getObject("data_validade", LocalDate.class),
                        rs.getBigDecimal("quantidade_atual"),
                        rs.getBoolean("vencido")),
                "%" + nomeProduto + "%");
    }

    public List<FuncionarioOpcao> listarFuncionarios() {
        String sql = """
                SELECT f.id_pessoa, p.nome
                  FROM funcionario f
                 INNER JOIN pessoa p ON (p.id_pessoa = f.id_pessoa)
                 ORDER BY p.nome
                """;

        return jdbc.query(sql,
                (rs, numLinha) -> new FuncionarioOpcao(rs.getInt("id_pessoa"), rs.getString("nome")));
    }

    public BigDecimal saldoDoLote(int idLote) {
        return jdbc.queryForObject(
                "SELECT quantidade_atual FROM lote WHERE id_lote = ?",
                BigDecimal.class, idLote);
    }

    /**
     * Insere a saída. Os gatilhos G1 (validação) e G2 (baixa do lote) rodam no banco.
     */
    public void registrar(int idLote, BigDecimal quantidade, String motivo, int idFuncionario) {
        jdbc.update("""
                        INSERT INTO saida (id_lote, quantidade, motivo, id_funcionario)
                        VALUES (?, ?, ?, ?)
                        """,
                idLote, quantidade, motivo, idFuncionario);
    }
}