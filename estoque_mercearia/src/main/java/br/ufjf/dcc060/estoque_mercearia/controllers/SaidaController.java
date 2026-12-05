package br.ufjf.dcc060.estoque_mercearia.controllers;

import br.ufjf.dcc060.estoque_mercearia.db.repositories.SaidaRepository;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataAccessException;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestParam;

import java.math.BigDecimal;
import java.util.List;

@Controller
public class SaidaController {
    private static final Logger log = LoggerFactory.getLogger(SaidaController.class);
    private static final List<String> MOTIVOS = List.of("CONSUMO", "VENDA", "PERDA", "DESCARTE");

    private final SaidaRepository saidas;

    public SaidaController(SaidaRepository saidas) {
        this.saidas = saidas;
    }

    @GetMapping("/saidas/nova")
    public String formulario(@RequestParam(required = false) String produto, Model model) {
        if (produto != null && !produto.isBlank()) {
            model.addAttribute("lotes", saidas.buscarLotesPorProduto(produto.trim()));
        }
        model.addAttribute("produto", produto);
        model.addAttribute("funcionarios", saidas.listarFuncionarios());
        model.addAttribute("motivos", MOTIVOS);
        return "saida";
    }

    @PostMapping("/saidas")
    public String registrar(@RequestParam int idLote,
                            @RequestParam BigDecimal quantidade,
                            @RequestParam String motivo,
                            @RequestParam int idFuncionario,
                            @RequestParam String produto,
                            Model model) {
        BigDecimal antes = saidas.saldoDoLote(idLote);
        try {
            saidas.registrar(idLote, quantidade, motivo, idFuncionario);
            BigDecimal depois = saidas.saldoDoLote(idLote);
            log.info("Saída registrada: lote {}, quantidade {}, motivo {}, saldo {} -> {}",
                    idLote, quantidade, motivo, antes, depois);
            model.addAttribute("sucesso",
                    "Saída registrada. Saldo do lote " + idLote + ": " + antes + " → " + depois);
        } catch (DataAccessException e) {
            String mensagem = e.getMostSpecificCause().getMessage();
            log.error("Saída barrada pelo banco: lote {}, quantidade {}, motivo {}\n{}",
                    idLote, quantidade, motivo, mensagem);
            model.addAttribute("erro", mensagem);
        }
        return formulario(produto, model);
    }
}