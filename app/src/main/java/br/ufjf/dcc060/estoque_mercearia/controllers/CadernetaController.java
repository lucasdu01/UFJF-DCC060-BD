package br.ufjf.dcc060.estoque_mercearia.controllers;

import br.ufjf.dcc060.estoque_mercearia.db.repositories.CadernetaRepository;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestParam;

@Controller
public class CadernetaController {

    private final CadernetaRepository caderneta;

    public CadernetaController(CadernetaRepository caderneta) {
        this.caderneta = caderneta;
    }

    @GetMapping("/caderneta")
    public String consultar(@RequestParam(required = false) String nome, Model model) {
        if (nome != null && !nome.isBlank()) {
            model.addAttribute("resultados", caderneta.buscarPorNome(nome.trim()));
        }
        model.addAttribute("nome", nome);
        return "caderneta";
    }
}